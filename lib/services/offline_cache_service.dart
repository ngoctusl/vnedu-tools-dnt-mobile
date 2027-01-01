import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import '../services/extension_storage_service.dart';

class LessonEntry {
  final String weekKey;
  final String weekLabel;
  final String thu;
  final int thuNum;
  final String ngay;
  final String ngayFull;
  final String buoi; // '1' = Sang, '2' = Chieu
  final String tietTkb;
  final String lop;
  final String mon;
  final String phanMon;
  final String khoi;
  final String ppctRaw;
  final String tenBai;
  final String ghiChu;
  final int trangThai;
  final bool isCustomDraft;
  final bool hasPpctIssue;
  final String? ppctIssueMessage;

  const LessonEntry({
    required this.weekKey,
    required this.weekLabel,
    required this.thu,
    required this.thuNum,
    required this.ngay,
    required this.ngayFull,
    required this.buoi,
    required this.tietTkb,
    required this.lop,
    required this.mon,
    required this.phanMon,
    required this.khoi,
    required this.ppctRaw,
    required this.tenBai,
    required this.ghiChu,
    this.trangThai = 0,
    this.isCustomDraft = false,
    this.hasPpctIssue = false,
    this.ppctIssueMessage,
  });

  String get uniqueKey =>
      '${weekKey}_${thuNum}_${buoi}_${tietTkb}_${lop}_$mon'.replaceAll(' ', '');

  String get buoiLabel => buoi == '2' ? 'Chiều' : 'Sáng';

  LessonEntry copyWith({
    String? ppctRaw,
    String? tenBai,
    String? ghiChu,
    int? trangThai,
    bool? isCustomDraft,
  }) {
    return LessonEntry(
      weekKey: weekKey,
      weekLabel: weekLabel,
      thu: thu,
      thuNum: thuNum,
      ngay: ngay,
      ngayFull: ngayFull,
      buoi: buoi,
      tietTkb: tietTkb,
      lop: lop,
      mon: mon,
      phanMon: phanMon,
      khoi: khoi,
      ppctRaw: ppctRaw ?? this.ppctRaw,
      tenBai: tenBai ?? this.tenBai,
      ghiChu: ghiChu ?? this.ghiChu,
      trangThai: trangThai ?? this.trangThai,
      isCustomDraft: isCustomDraft ?? this.isCustomDraft,
      hasPpctIssue: hasPpctIssue,
      ppctIssueMessage: ppctIssueMessage,
    );
  }

  Map<String, dynamic> toCustomJson() => {
        'weekKey': weekKey,
        'weekLabel': weekLabel,
        'thu': thu,
        'thuNum': thuNum,
        'ngay': ngay,
        'ngayFull': ngayFull,
        'buoi': buoi,
        'tietTkb': tietTkb,
        'lop': lop,
        'mon': mon,
        'phanMon': phanMon,
        'khoi': khoi,
        'ppctRaw': ppctRaw,
        'tenBai': tenBai,
        'ghiChu': ghiChu,
        'trangThai': trangThai,
      };
}

class UnsignedAlertEntry {
  final int tuan;
  final String ngay;
  final int thuNum;
  final String thuBuoi;
  final String buoi;
  final String tiet;
  final String lop;
  final String mon;
  final int soTiet;

  const UnsignedAlertEntry({
    required this.tuan,
    required this.ngay,
    required this.thuNum,
    required this.thuBuoi,
    required this.buoi,
    required this.tiet,
    required this.lop,
    required this.mon,
    required this.soTiet,
  });

  factory UnsignedAlertEntry.fromMap(Map<String, dynamic> m) {
    return UnsignedAlertEntry(
      tuan: (m['tuan'] as num?)?.toInt() ?? 0,
      ngay: (m['ngay'] ?? '').toString(),
      thuNum: (m['thuNum'] as num?)?.toInt() ?? 0,
      thuBuoi: (m['thuBuoi'] ?? '').toString(),
      buoi: (m['buoi'] ?? '').toString(),
      tiet: (m['tiet'] ?? '').toString(),
      lop: (m['lop'] ?? '').toString(),
      mon: (m['mon'] ?? '').toString(),
      soTiet: (m['soTiet'] as num?)?.toInt() ?? 1,
    );
  }
}

class StudentEntry {
  final String hoTen;
  final String lop;
  final int classTotal;
  final int classFemale;
  final int classBoarding;
  final String ngaySinh;
  final String gioiTinh;
  final String danToc;
  final String diaChi;
  final String maHs;
  final String cccd;
  final String sdt;
  final String hoTenBo;
  final String hoTenMe;
  final String nguoiGiamHo;
  final bool isBoarding;

  const StudentEntry({
    required this.hoTen,
    required this.lop,
    this.classTotal = 0,
    this.classFemale = 0,
    this.classBoarding = 0,
    this.ngaySinh = '',
    this.gioiTinh = '',
    this.danToc = '',
    this.diaChi = '',
    this.maHs = '',
    this.cccd = '',
    this.sdt = '',
    this.hoTenBo = '',
    this.hoTenMe = '',
    this.nguoiGiamHo = '',
    this.isBoarding = false,
  });

  bool get hasExtendedInfo =>
      ngaySinh.isNotEmpty ||
      gioiTinh.isNotEmpty ||
      danToc.isNotEmpty ||
      diaChi.isNotEmpty ||
      maHs.isNotEmpty ||
      cccd.isNotEmpty ||
      sdt.isNotEmpty ||
      hoTenBo.isNotEmpty ||
      hoTenMe.isNotEmpty ||
      nguoiGiamHo.isNotEmpty ||
      isBoarding;
}

class LocalLbgEdit {
  final String ppctRaw;
  final String tenBai;
  final String ghiChu;
  final int trangThai;
  final String updatedAt;

  const LocalLbgEdit({
    required this.ppctRaw,
    required this.tenBai,
    required this.ghiChu,
    this.trangThai = 0,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'ppctRaw': ppctRaw,
        'tenBai': tenBai,
        'ghiChu': ghiChu,
        'trangThai': trangThai,
        'updatedAt': updatedAt,
      };

  factory LocalLbgEdit.fromJson(Map<String, dynamic> json) => LocalLbgEdit(
        ppctRaw: (json['ppctRaw'] ?? '').toString(),
        tenBai: (json['tenBai'] ?? '').toString(),
        ghiChu: (json['ghiChu'] ?? '').toString(),
        trangThai: (json['trangThai'] as num?)?.toInt() ?? 0,
        updatedAt: (json['updatedAt'] ?? '').toString(),
      );
}

class LbgWarningGroup {
  final String lop;
  final String label;
  final int lessonCount;
  final int distinctWeeks;
  final String ppctRange;
  final List<String> issueTexts;
  final List<String> noteTexts;
  final bool isNoteOnly;

  const LbgWarningGroup({
    required this.lop,
    required this.label,
    required this.lessonCount,
    required this.distinctWeeks,
    required this.ppctRange,
    required this.issueTexts,
    this.noteTexts = const [],
    this.isNoteOnly = false,
  });

  bool get hasIssues => !isNoteOnly && issueTexts.isNotEmpty;
  bool get hasNotes => noteTexts.isNotEmpty;
}

class OfflineDashboardData {
  final String teacherName;
  final String schoolYear;
  final String hocKy;
  final String lbgUpdatedAt;
  final String alertsUpdatedAt;
  final String studentsUpdatedAt;
  final String lastSyncedAt;
  final List<LessonEntry> lessons;
  final List<UnsignedAlertEntry> unsignedAlerts;
  final Set<String> signedSlotKeys;
  final List<StudentEntry> students;
  final Map<String, Map<String, dynamic>> classStats;
  final int ppctIssueCount;
  final List<LbgWarningGroup> lbgWarningGroups;
  final int lbgMaxApprovedWeek;
  final int lbgMaxTcmWeek;
  final List<int> lbgMissingTransferWeeks;
  final int kySoGvbmPendingCount;
  final int kySoGvcnReadyCount;
  final int kySoGvcnTotalCount;
  final int kySoBghPendingCount;
  final List<String> kySoPendingNames;
  final int giaoAnUnsignedGvCount;
  final int giaoAnPendingReviewCount;
  final int giaoAnRejectedCount;
  final int giaoAnDraftCount;
  final List<String> giaoAnUnsignedNames;
  final List<String> giaoAnPendingReviewNames;
  final int giaoAnMissingWeekNum;
  final List<String> giaoAnMissingSubjects;
  final int soKetMonth;
  final String soKetLopName;
  final int soKetTotalWeeksInMonth;
  final List<String> soKetMissingWeekLabels;
  final List<int> soKetMissingWeekNums;
  final Map<String, LocalLbgEdit> localEdits;
  final List<String> reviewPresets;
  final List<String> testReviewPresets;
  final List<String> testLessonKeywords;
  final bool testLessonIgnoreAccents;

  const OfflineDashboardData({
    this.teacherName = '',
    this.schoolYear = '',
    this.hocKy = 'ALL',
    this.lbgUpdatedAt = '',
    this.alertsUpdatedAt = '',
    this.studentsUpdatedAt = '',
    this.lastSyncedAt = '',
    this.lessons = const [],
    this.unsignedAlerts = const [],
    this.signedSlotKeys = const <String>{},
    this.students = const [],
    this.classStats = const {},
    this.ppctIssueCount = 0,
    this.lbgWarningGroups = const [],
    this.lbgMaxApprovedWeek = 0,
    this.lbgMaxTcmWeek = 0,
    this.lbgMissingTransferWeeks = const [],
    this.kySoGvbmPendingCount = 0,
    this.kySoGvcnReadyCount = 0,
    this.kySoGvcnTotalCount = 0,
    this.kySoBghPendingCount = 0,
    this.kySoPendingNames = const [],
    this.giaoAnUnsignedGvCount = 0,
    this.giaoAnPendingReviewCount = 0,
    this.giaoAnRejectedCount = 0,
    this.giaoAnDraftCount = 0,
    this.giaoAnUnsignedNames = const [],
    this.giaoAnPendingReviewNames = const [],
    this.giaoAnMissingWeekNum = 0,
    this.giaoAnMissingSubjects = const [],
    this.soKetMonth = 0,
    this.soKetLopName = '',
    this.soKetTotalWeeksInMonth = 0,
    this.soKetMissingWeekLabels = const [],
    this.soKetMissingWeekNums = const [],
    this.localEdits = const {},
    this.reviewPresets = const [
      'Học sinh tích cực, hiểu bài.',
      'Lớp ngoan, chuẩn bị bài tốt.',
      'Hoàn thành nội dung bài học.',
      'Học sinh chú ý nghe giảng, thực hành tốt.',
    ],
    this.testReviewPresets = const ['Lớp nghiêm túc'],
    this.testLessonKeywords = const ['Kiểm tra'],
    this.testLessonIgnoreAccents = true,
  });
}

class OfflineCacheService {
  static const String _localEditsKey = 'mobileLbgLocalEdits';
  static const String _customLessonsKey = 'mobileLbgCustomLessons';
  static const String _lastSyncedKey = 'mobileLastSyncedAt';
  static const String _kySoSdbSummaryKey = 'mobileKySoSdbSummary';
  static const String _giaoAnSummaryKey = 'mobileGiaoAnSummary';
  static const String _soKetGvcnSummaryKey = 'mobileSoKetGvcnSummary';

  final ExtensionStorageService _storage;

  OfflineCacheService(this._storage);

  Future<OfflineDashboardData> loadDashboardData() async {
    final data = await _storage.getItems([
      'loginInfo',
      'lbgKhdhData',
      'lbgApprovalStatus',
      'unsignedAlertsData',
      'sdbSignedData',
      'savedStudentsByClass',
      'savedStudentProfilesByClass',
      'studentClassStats',
      'studentsMeta',
      'savedConfig',
      _localEditsKey,
      _customLessonsKey,
      _lastSyncedKey,
      _kySoSdbSummaryKey,
      _giaoAnSummaryKey,
      _soKetGvcnSummaryKey,
    ]);

    final loginInfo = data['loginInfo'] is Map
        ? Map<String, dynamic>.from(data['loginInfo'] as Map)
        : <String, dynamic>{};

    final teacherName = (loginInfo['hoTen'] ?? '').toString().trim();
    final schoolYear = (loginInfo['namHoc'] ?? '').toString().trim();

    // Local edits map
    final rawEdits = data[_localEditsKey];
    final localEdits = <String, LocalLbgEdit>{};
    if (rawEdits is Map) {
      for (final entry in rawEdits.entries) {
        if (entry.value is Map) {
          localEdits[entry.key.toString()] = LocalLbgEdit.fromJson(
            Map<String, dynamic>.from(entry.value as Map),
          );
        }
      }
    }

    // Lessons from lbgKhdhData
    final lbg = data['lbgKhdhData'] is Map
        ? Map<String, dynamic>.from(data['lbgKhdhData'] as Map)
        : <String, dynamic>{};
    final hocKy = (lbg['hocKy'] ?? 'ALL').toString();
    final lbgUpdatedAt = (lbg['updatedAt'] ?? '').toString();
    final analysis = lbg['analysis'] is Map
        ? Map<String, dynamic>.from(lbg['analysis'] as Map)
        : <String, dynamic>{};
    final ppctIssueCount = (analysis['totalIssues'] as num?)?.toInt() ?? 0;
    final issueMap = analysis['lessonIssuesMap'] is Map
        ? Map<String, dynamic>.from(analysis['lessonIssuesMap'] as Map)
        : <String, dynamic>{};
    final lbgWarningGroups = <LbgWarningGroup>[];
    final rawAnalyzed = analysis['analyzed'];
    if (rawAnalyzed is List) {
      for (final item in rawAnalyzed) {
        if (item is! Map) continue;
        final g = Map<String, dynamic>.from(item);
        final fp = g['firstPpct'];
        final lp = g['lastPpct'];
        final rangeTxt = (fp != null && lp != null) ? 'PPCT $fp→$lp' : 'Chưa rõ PPCT';
        final rawIssues = g['issues'];
        final texts = <String>[];
        if (rawIssues is List) {
          for (final it in rawIssues) {
            if (it is Map && (it['text'] ?? '').toString().trim().isNotEmpty) {
              texts.add(it['text'].toString().trim());
            } else if (it is String && it.trim().isNotEmpty) {
              texts.add(it.trim());
            }
          }
        }
        final rawNotes = g['notes'];
        final notes = <String>[];
        if (rawNotes is List) {
          for (final n in rawNotes) {
            final s = n.toString().trim();
            if (s.isNotEmpty) notes.add(s);
          }
        }
        lbgWarningGroups.add(LbgWarningGroup(
          lop: (g['lop'] ?? '').toString().trim(),
          label: (g['label'] ?? g['mon'] ?? '').toString().trim(),
          lessonCount: (g['lessonCount'] as num?)?.toInt() ?? 0,
          distinctWeeks: (g['distinctWeeks'] as num?)?.toInt() ?? 0,
          ppctRange: rangeTxt,
          issueTexts: texts,
          noteTexts: notes,
          isNoteOnly: false,
        ));
      }
    }
    final rawSkipped = analysis['skipped'];
    if (rawSkipped is List) {
      for (final item in rawSkipped) {
        if (item is! Map) continue;
        final g = Map<String, dynamic>.from(item);
        final fp = g['firstPpct'];
        final lp = g['lastPpct'];
        final rangeTxt = (fp != null && lp != null) ? 'PPCT $fp→$lp' : 'Dạy thay';
        final reason = (g['reason'] ?? '').toString().trim();
        lbgWarningGroups.add(LbgWarningGroup(
          lop: (g['lop'] ?? '').toString().trim(),
          label: (g['label'] ?? g['mon'] ?? '').toString().trim(),
          lessonCount: (g['lessonCount'] as num?)?.toInt() ?? 0,
          distinctWeeks: (g['distinctWeeks'] as num?)?.toInt() ?? 0,
          ppctRange: rangeTxt,
          issueTexts: const [],
          noteTexts: reason.isNotEmpty ? [reason] : const [],
          isNoteOnly: true,
        ));
      }
    }
    final approval = data['lbgApprovalStatus'] is Map
        ? Map<String, dynamic>.from(data['lbgApprovalStatus'] as Map)
        : <String, dynamic>{};
    final lbgMaxApprovedWeek =
        (approval['maxBghWeek'] as num?)?.toInt() ??
        (approval['maxApprovedWeek'] as num?)?.toInt() ??
        0;
    final lbgMaxTcmWeek = (approval['maxTcmWeek'] as num?)?.toInt() ?? 0;
    final lbgMissingTransferWeeks = <int>[];
    if (approval['missingTransferWeeks'] is List) {
      for (final w in (approval['missingTransferWeeks'] as List)) {
        final wn = int.tryParse(w.toString()) ?? 0;
        if (wn > 0) lbgMissingTransferWeeks.add(wn);
      }
    }
    final resolvedMaxApprovedWeek = lbgMaxApprovedWeek > 0
        ? lbgMaxApprovedWeek
        : (lbgMissingTransferWeeks.isNotEmpty
            ? lbgMissingTransferWeeks.reduce((a, b) => a > b ? a : b)
            : 0);

    final lessons = <LessonEntry>[];
    final rawLessons = lbg['lessons'];
    if (rawLessons is List) {
      for (int i = 0; i < rawLessons.length; i++) {
        final item = rawLessons[i];
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final weekKey = (m['weekKey'] ?? '').toString();
        final thuStr = (m['thu'] ?? '').toString();
        final thuNum = (m['thuNum'] as num?)?.toInt() ??
            int.tryParse(RegExp(r'\d').firstMatch(thuStr)?.group(0) ?? '0') ??
            0;

        final issueRaw = issueMap['$i'] ?? issueMap[i.toString()];
        final hasIssue = issueRaw != null;
        final issueMsg = issueRaw is Map
            ? (issueRaw['message'] ?? issueRaw['reason'] ?? 'Nghi ngờ nhảy tiết PPCT')
                .toString()
            : (issueRaw is String ? issueRaw : null);

        var entry = LessonEntry(
          weekKey: weekKey,
          weekLabel: (m['weekLabel'] ?? 'Tuần $weekKey').toString(),
          thu: thuStr,
          thuNum: thuNum,
          ngay: (m['ngay'] ?? '').toString(),
          ngayFull: (m['ngayFull'] ?? m['ngay'] ?? '').toString(),
          buoi: (m['buoi'] ?? '1').toString(),
          tietTkb: (m['tietTkb'] ?? '').toString(),
          lop: (m['lop'] ?? '').toString(),
          mon: (m['mon'] ?? '').toString(),
          phanMon: (m['phanMon'] ?? '').toString(),
          khoi: (m['khoi'] ?? '').toString(),
          ppctRaw: (m['ppctRaw'] ?? '').toString(),
          tenBai: (m['tenBai'] ?? '').toString(),
          ghiChu: (m['ghiChu'] ?? '').toString(),
          hasPpctIssue: hasIssue,
          ppctIssueMessage: issueMsg,
        );

        final edit = localEdits[entry.uniqueKey];
        if (edit != null) {
          entry = entry.copyWith(
            ppctRaw: edit.ppctRaw,
            tenBai: edit.tenBai,
            ghiChu: edit.ghiChu,
            trangThai: edit.trangThai,
          );
        }
        lessons.add(entry);
      }
    }

    // Gộp các tiết nháp / tuần mới tạo trên máy (không trùng với tiết đã đồng bộ)
    final existingKeys = lessons.map((e) => e.uniqueKey).toSet();
    final rawCustom = data[_customLessonsKey];
    if (rawCustom is List) {
      for (final item in rawCustom) {
        if (item is! Map) continue;
        final m = Map<String, dynamic>.from(item);
        final wk = (m['weekKey'] ?? '').toString();
        final thuNum = (m['thuNum'] as num?)?.toInt() ?? 2;
        var entry = LessonEntry(
          weekKey: wk,
          weekLabel: (m['weekLabel'] ?? 'Tuần $wk').toString(),
          thu: (m['thu'] ?? 'Thứ $thuNum').toString(),
          thuNum: thuNum,
          ngay: (m['ngay'] ?? '').toString(),
          ngayFull: (m['ngayFull'] ?? m['ngay'] ?? '').toString(),
          buoi: (m['buoi'] ?? '1').toString(),
          tietTkb: (m['tietTkb'] ?? '1').toString(),
          lop: (m['lop'] ?? '').toString(),
          mon: (m['mon'] ?? '').toString(),
          phanMon: (m['phanMon'] ?? '').toString(),
          khoi: (m['khoi'] ?? '').toString(),
          ppctRaw: (m['ppctRaw'] ?? '').toString(),
          tenBai: (m['tenBai'] ?? '').toString(),
          ghiChu: (m['ghiChu'] ?? '').toString(),
          trangThai: (m['trangThai'] as num?)?.toInt() ?? 0,
          isCustomDraft: true,
        );
        if (!existingKeys.contains(entry.uniqueKey)) {
          final edit = localEdits[entry.uniqueKey];
          if (edit != null) {
            entry = entry.copyWith(
              ppctRaw: edit.ppctRaw,
              tenBai: edit.tenBai,
              ghiChu: edit.ghiChu,
              trangThai: edit.trangThai,
            );
          }
          lessons.add(entry);
          existingKeys.add(entry.uniqueKey);
        }
      }
    }

    // Unsigned alerts
    final rawAlerts = data['unsignedAlertsData'] is Map
        ? Map<String, dynamic>.from(data['unsignedAlertsData'] as Map)
        : <String, dynamic>{};
    final alertsUpdatedAt = (rawAlerts['updatedAt'] ?? '').toString();
    final alerts = <UnsignedAlertEntry>[];
    if (rawAlerts['items'] is List) {
      for (final a in (rawAlerts['items'] as List)) {
        if (a is Map) {
          alerts.add(UnsignedAlertEntry.fromMap(Map<String, dynamic>.from(a)));
        }
      }
    }

    // Signed SĐB slots (nguồn đối chiếu chính xác từ sdbSignedData.lessons)
    final signedSlotKeys = <String>{};
    final rawSdbSigned = data['sdbSignedData'] is Map
        ? Map<String, dynamic>.from(data['sdbSignedData'] as Map)
        : <String, dynamic>{};
    if (rawSdbSigned['lessons'] is List) {
      String normBuoiS(String raw) {
        final s = normalizeVn(raw);
        if (s == '2' || s.contains('chieu') || s == 'c') return '2';
        if (s == '1' || s.contains('sang') || s == 's') return '1';
        return '';
      }
      for (final item in (rawSdbSigned['lessons'] as List)) {
        if (item is! Map) continue;
        final wStr = (item['weekKey'] ?? item['tuan'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
        final thuStr = (item['thuNum'] ?? item['thu'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
        final buoiStr = normBuoiS((item['buoi'] ?? item['buoiKey'] ?? '').toString());
        final tietRaw = (item['tietTkb'] ?? item['tiet'] ?? '').toString();
        final lopStr = (item['lop'] ?? '').toString().trim().toUpperCase();
        if (wStr.isEmpty || thuStr.isEmpty || lopStr.isEmpty) continue;
        final tietNums = RegExp(r'\d+').allMatches(tietRaw).map((m) => m.group(0)!).toList();
        for (final tNum in tietNums) {
          if (buoiStr.isNotEmpty) {
            signedSlotKeys.add('$wStr|$thuStr|$buoiStr|$tNum|$lopStr');
          }
          signedSlotKeys.add('$wStr|$thuStr|*|$tNum|$lopStr');
        }
      }
    }

    // Students
    final rawStudents = data['savedStudentsByClass'];
    final rawStudentProfiles = data['savedStudentProfilesByClass'];
    final rawStats = data['studentClassStats'];
    final studentsMeta = data['studentsMeta'] is Map
        ? Map<String, dynamic>.from(data['studentsMeta'] as Map)
        : <String, dynamic>{};
    final studentsUpdatedAt = (studentsMeta['updatedAt'] ?? '').toString();

    final classStats = <String, Map<String, dynamic>>{};
    if (rawStats is Map) {
      for (final e in rawStats.entries) {
        if (e.value is Map) {
          classStats[e.key.toString()] =
              Map<String, dynamic>.from(e.value as Map);
        }
      }
    }

    final profileListByClass = <String, List<Map<String, dynamic>>>{};
    final profileQueuesByClass = <String, Map<String, List<Map<String, dynamic>>>>{};
    if (rawStudentProfiles is Map) {
      for (final e in rawStudentProfiles.entries) {
        final lop = e.key.toString();
        final rawList = <Map<String, dynamic>>[];
        final byName = <String, List<Map<String, dynamic>>>{};
        if (e.value is List) {
          for (final item in (e.value as List)) {
            if (item is Map) {
              final m = Map<String, dynamic>.from(item);
              rawList.add(m);
              final nameKey = normalizeVn((m['n'] ?? m['hoTen'] ?? '').toString()).trim();
              if (nameKey.isNotEmpty) {
                byName.putIfAbsent(nameKey, () => <Map<String, dynamic>>[]).add(m);
              }
            }
          }
        }
        profileListByClass[lop] = rawList;
        profileQueuesByClass[lop] = byName;
      }
    }

    final students = <StudentEntry>[];
    if (rawStudents is Map) {
      for (final e in rawStudents.entries) {
        final lop = e.key.toString();
        final st = classStats[lop] ?? const {};
        final list = e.value is List ? (e.value as List) : const [];
        final clsProfList = profileListByClass[lop] ?? const <Map<String, dynamic>>[];
        final clsProfQueues = profileQueuesByClass[lop] ?? const <String, List<Map<String, dynamic>>>{};
        final consumedCount = <String, int>{};
        for (int idx = 0; idx < list.length; idx++) {
          final hoTenStr = list[idx].toString();
          final nameKey = normalizeVn(hoTenStr).trim();
          Map<String, dynamic>? prof;
          // Ưu tiên khớp 1-1 theo đúng vị trí STT danh sách lớp (tránh lẫn HS trùng tên)
          if (idx < clsProfList.length) {
            final atIdx = clsProfList[idx];
            final atIdxKey = normalizeVn((atIdx['n'] ?? atIdx['hoTen'] ?? '').toString()).trim();
            if (atIdxKey == nameKey) {
              prof = atIdx;
            }
          }
          if (prof == null) {
            final q = clsProfQueues[nameKey];
            if (q != null && q.isNotEmpty) {
              final used = consumedCount[nameKey] ?? 0;
              prof = used < q.length ? q[used] : q.last;
              consumedCount[nameKey] = used + 1;
            }
          }
          final btVal = prof?['bt'];
          final isBoarding = btVal == 1 || btVal == true || btVal == '1';
          students.add(
            StudentEntry(
              hoTen: hoTenStr,
              lop: lop,
              classTotal: (st['total'] as num?)?.toInt() ?? list.length,
              classFemale: (st['female'] as num?)?.toInt() ?? 0,
              classBoarding: (st['boarding'] as num?)?.toInt() ?? 0,
              ngaySinh: (prof?['ns'] ?? '').toString().trim(),
              gioiTinh: (prof?['gt'] ?? '').toString().trim(),
              danToc: (prof?['dt'] ?? '').toString().trim(),
              diaChi: (prof?['dc'] ?? '').toString().trim(),
              maHs: (prof?['ma'] ?? '').toString().trim(),
              cccd: (prof?['cccd'] ?? '').toString().trim(),
              sdt: (prof?['sdt'] ?? '').toString().trim(),
              hoTenBo: (prof?['bo'] ?? '').toString().trim(),
              hoTenMe: (prof?['me'] ?? '').toString().trim(),
              nguoiGiamHo: (prof?['gh'] ?? '').toString().trim(),
              isBoarding: isBoarding,
            ),
          );
        }
      }
    }

    // Review presets from savedConfig
    final savedCfg = data['savedConfig'] is Map
        ? Map<String, dynamic>.from(data['savedConfig'] as Map)
        : <String, dynamic>{};
    final rawNx = (savedCfg['nhanXet'] ?? '').toString().trim();
    final presets = rawNx.isNotEmpty
        ? rawNx
            .split(RegExp(r'[;\r\n]+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList()
        : const [
            'Học sinh tích cực, hiểu bài.',
            'Lớp ngoan, chuẩn bị bài tốt.',
            'Hoàn thành nội dung bài học.',
            'Học sinh chú ý nghe giảng, thực hành tốt.',
          ];
    final rawTestNx = (savedCfg['nhanXetKiemTra'] ?? '').toString().trim();
    final testPresets = rawTestNx.isNotEmpty
        ? rawTestNx
            .split(RegExp(r'[;\r\n]+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList()
        : const ['Lớp nghiêm túc'];
    final rawTestKeys = (savedCfg['dauHieuNhanBiet'] ?? '').toString().trim();
    final testKeywords = rawTestKeys.isNotEmpty
        ? rawTestKeys
            .split(RegExp(r'[,;|\r\n]+'))
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList()
        : const ['Kiểm tra'];
    final testIgnoreAccents = savedCfg['dauHieuKhongDau'] != false;

    final kySoRaw = data[_kySoSdbSummaryKey] is Map
        ? Map<String, dynamic>.from(data[_kySoSdbSummaryKey] as Map)
        : <String, dynamic>{};
    final kySoGvbmPendingCount = (kySoRaw['gvbmPendingCount'] as num?)?.toInt() ?? 0;
    final kySoGvcnReadyCount = (kySoRaw['gvcnReadyCount'] as num?)?.toInt() ?? 0;
    final kySoGvcnTotalCount = (kySoRaw['gvcnTotalCount'] as num?)?.toInt() ?? 0;
    final kySoBghPendingCount = (kySoRaw['bghPendingCount'] as num?)?.toInt() ?? 0;
    final kySoPendingNames = kySoRaw['pendingNames'] is List
        ? (kySoRaw['pendingNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];

    final giaoAnRaw = data[_giaoAnSummaryKey] is Map
        ? Map<String, dynamic>.from(data[_giaoAnSummaryKey] as Map)
        : <String, dynamic>{};
    final giaoAnUnsignedGvCount = (giaoAnRaw['unsignedGvCount'] as num?)?.toInt() ?? 0;
    final giaoAnPendingReviewCount = (giaoAnRaw['pendingReviewCount'] as num?)?.toInt() ?? 0;
    final giaoAnRejectedCount = (giaoAnRaw['rejectedCount'] as num?)?.toInt() ?? 0;
    final giaoAnDraftCount = (giaoAnRaw['draftCount'] as num?)?.toInt() ?? 0;
    final giaoAnUnsignedNames = giaoAnRaw['unsignedGvNames'] is List
        ? (giaoAnRaw['unsignedGvNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    final giaoAnPendingReviewNames = giaoAnRaw['pendingReviewNames'] is List
        ? (giaoAnRaw['pendingReviewNames'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    final giaoAnMissingWeekNum = (giaoAnRaw['missingWeekNum'] as num?)?.toInt() ?? 0;
    final giaoAnMissingSubjects = giaoAnRaw['missingSubjects'] is List
        ? (giaoAnRaw['missingSubjects'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];

    final soKetRaw = data[_soKetGvcnSummaryKey] is Map
        ? Map<String, dynamic>.from(data[_soKetGvcnSummaryKey] as Map)
        : <String, dynamic>{};
    final soKetMonth = (soKetRaw['thang'] as num?)?.toInt() ?? 0;
    final soKetLopName = (soKetRaw['lopName'] ?? '').toString();
    final soKetTotalWeeksInMonth = (soKetRaw['totalWeeksInMonth'] as num?)?.toInt() ?? 0;
    final soKetMissingWeekLabels = soKetRaw['missingWeekLabels'] is List
        ? (soKetRaw['missingWeekLabels'] as List).map((e) => e.toString()).where((e) => e.isNotEmpty).toList()
        : <String>[];
    final soKetMissingWeekNums = soKetRaw['missingWeekNums'] is List
        ? (soKetRaw['missingWeekNums'] as List)
            .map((e) => int.tryParse(e.toString()) ?? 0)
            .where((e) => e > 0)
            .toList()
        : <int>[];

    return OfflineDashboardData(
      teacherName: teacherName,
      schoolYear: schoolYear,
      hocKy: hocKy,
      lbgUpdatedAt: lbgUpdatedAt,
      alertsUpdatedAt: alertsUpdatedAt,
      studentsUpdatedAt: studentsUpdatedAt,
      lastSyncedAt: (data[_lastSyncedKey] ?? '').toString(),
      lessons: lessons,
      unsignedAlerts: alerts,
      signedSlotKeys: signedSlotKeys,
      students: students,
      classStats: classStats,
      ppctIssueCount: ppctIssueCount,
      lbgWarningGroups: lbgWarningGroups,
      lbgMaxApprovedWeek: resolvedMaxApprovedWeek,
      lbgMaxTcmWeek: lbgMaxTcmWeek,
      lbgMissingTransferWeeks: lbgMissingTransferWeeks,
      kySoGvbmPendingCount: kySoGvbmPendingCount,
      kySoGvcnReadyCount: kySoGvcnReadyCount,
      kySoGvcnTotalCount: kySoGvcnTotalCount,
      kySoBghPendingCount: kySoBghPendingCount,
      kySoPendingNames: kySoPendingNames,
      giaoAnUnsignedGvCount: giaoAnUnsignedGvCount,
      giaoAnPendingReviewCount: giaoAnPendingReviewCount,
      giaoAnRejectedCount: giaoAnRejectedCount,
      giaoAnDraftCount: giaoAnDraftCount,
      giaoAnUnsignedNames: giaoAnUnsignedNames,
      giaoAnPendingReviewNames: giaoAnPendingReviewNames,
      giaoAnMissingWeekNum: giaoAnMissingWeekNum,
      giaoAnMissingSubjects: giaoAnMissingSubjects,
      soKetMonth: soKetMonth,
      soKetLopName: soKetLopName,
      soKetTotalWeeksInMonth: soKetTotalWeeksInMonth,
      soKetMissingWeekLabels: soKetMissingWeekLabels,
      soKetMissingWeekNums: soKetMissingWeekNums,
      localEdits: localEdits,
      reviewPresets: presets,
      testReviewPresets: testPresets,
      testLessonKeywords: testKeywords,
      testLessonIgnoreAccents: testIgnoreAccents,
    );
  }

  Future<void> saveKySoSdbSummary({
    required int gvbmPendingCount,
    required int gvcnReadyCount,
    required int gvcnTotalCount,
    int bghPendingCount = 0,
    required List<String> pendingNames,
  }) async {
    await _storage.setItems({
      _kySoSdbSummaryKey: {
        'gvbmPendingCount': gvbmPendingCount,
        'gvcnReadyCount': gvcnReadyCount,
        'gvcnTotalCount': gvcnTotalCount,
        'bghPendingCount': bghPendingCount,
        'pendingNames': pendingNames.take(8).toList(),
        'updatedAt': DateTime.now().toIso8601String(),
      },
    });
  }

  Future<void> saveGiaoAnSummary({
    required int unsignedGvCount,
    required int pendingReviewCount,
    required int rejectedCount,
    required int draftCount,
    List<String> unsignedGvNames = const [],
    List<String> pendingReviewNames = const [],
    int? missingWeekNum,
    List<String>? missingSubjects,
  }) async {
    int resolvedMissingWeek = missingWeekNum ?? 0;
    List<String> resolvedMissingSubjects = missingSubjects ?? const [];
    if (missingWeekNum == null || missingSubjects == null) {
      try {
        final prev = await _storage.getItems([_giaoAnSummaryKey]);
        final prevMap = prev[_giaoAnSummaryKey] is Map
            ? Map<String, dynamic>.from(prev[_giaoAnSummaryKey] as Map)
            : const <String, dynamic>{};
        if (missingWeekNum == null) {
          resolvedMissingWeek = (prevMap['missingWeekNum'] as num?)?.toInt() ?? 0;
        }
        if (missingSubjects == null && prevMap['missingSubjects'] is List) {
          resolvedMissingSubjects = (prevMap['missingSubjects'] as List)
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } catch (_) {}
    }
    await _storage.setItems({
      _giaoAnSummaryKey: {
        'unsignedGvCount': unsignedGvCount,
        'pendingReviewCount': pendingReviewCount,
        'rejectedCount': rejectedCount,
        'draftCount': draftCount,
        'unsignedGvNames': unsignedGvNames.take(6).toList(),
        'pendingReviewNames': pendingReviewNames.take(6).toList(),
        'missingWeekNum': resolvedMissingWeek,
        'missingSubjects': resolvedMissingSubjects.take(12).toList(),
        'updatedAt': DateTime.now().toIso8601String(),
      },
    });
  }

  Future<void> saveSoKetGvcnSummary({
    required int thang,
    required String lopName,
    required int totalWeeksInMonth,
    required List<String> missingWeekLabels,
    required List<int> missingWeekNums,
  }) async {
    await _storage.setItems({
      _soKetGvcnSummaryKey: {
        'thang': thang,
        'lopName': lopName,
        'totalWeeksInMonth': totalWeeksInMonth,
        'missingWeekLabels': missingWeekLabels,
        'missingWeekNums': missingWeekNums,
        'updatedAt': DateTime.now().toIso8601String(),
      },
    });
  }

  Future<void> saveLocalLbgEdit(String uniqueKey, LocalLbgEdit edit) async {
    final res = await _storage.getItems([_localEditsKey]);
    final map = res[_localEditsKey] is Map
        ? Map<String, dynamic>.from(res[_localEditsKey] as Map)
        : <String, dynamic>{};
    map[uniqueKey] = edit.toJson();
    await _storage.setItems({_localEditsKey: map});
  }

  Future<void> removeLocalLbgEdit(String uniqueKey) async {
    final res = await _storage.getItems([_localEditsKey]);
    final map = res[_localEditsKey] is Map
        ? Map<String, dynamic>.from(res[_localEditsKey] as Map)
        : <String, dynamic>{};
    if (map.remove(uniqueKey) != null) {
      await _storage.setItems({_localEditsKey: map});
    }
  }

  Future<void> saveCustomLbgLessons(List<LessonEntry> newLessons, {String? replaceWeekKey}) async {
    final res = await _storage.getItems([_customLessonsKey]);
    final existing = <Map<String, dynamic>>[];
    if (res[_customLessonsKey] is List) {
      for (final it in (res[_customLessonsKey] as List)) {
        if (it is Map) {
          final m = Map<String, dynamic>.from(it);
          if (replaceWeekKey != null && (m['weekKey'] ?? '').toString() == replaceWeekKey) {
            continue;
          }
          existing.add(m);
        }
      }
    }
    final newKeys = newLessons.map((e) => e.uniqueKey).toSet();
    existing.removeWhere((m) {
      final k = '${m['weekKey']}_${m['thuNum']}_${m['buoi']}_${m['tietTkb']}_${m['lop']}_${m['mon']}'
          .replaceAll(' ', '');
      return newKeys.contains(k);
    });
    for (final l in newLessons) {
      existing.add(l.toCustomJson());
    }
    await _storage.setItems({_customLessonsKey: existing});
  }

  Future<void> removeCustomLbgLesson(String uniqueKey) async {
    final res = await _storage.getItems([_customLessonsKey]);
    if (res[_customLessonsKey] is! List) return;
    final list = <Map<String, dynamic>>[];
    for (final it in (res[_customLessonsKey] as List)) {
      if (it is! Map) continue;
      final m = Map<String, dynamic>.from(it);
      final k = '${m['weekKey']}_${m['thuNum']}_${m['buoi']}_${m['tietTkb']}_${m['lop']}_${m['mon']}'
          .replaceAll(' ', '');
      if (k != uniqueKey) list.add(m);
    }
    await _storage.setItems({_customLessonsKey: list});
  }

  Future<void> removeCustomLbgWeek(String weekKey) async {
    final res = await _storage.getItems([_customLessonsKey]);
    if (res[_customLessonsKey] is! List) return;
    final list = <Map<String, dynamic>>[];
    for (final it in (res[_customLessonsKey] as List)) {
      if (it is! Map) continue;
      final m = Map<String, dynamic>.from(it);
      if ((m['weekKey'] ?? '').toString() != weekKey) list.add(m);
    }
    await _storage.setItems({_customLessonsKey: list});
  }

  static const String _autoCreateLbgPrefsKey = 'dnt_lbg_auto_create_weekend_v1';
  static const String _autoCreateLbgLastWeekKey = 'dnt_lbg_auto_create_last_week_v1';

  static Future<bool> isAutoCreateWeekendLbgEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_autoCreateLbgPrefsKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setAutoCreateWeekendLbgEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_autoCreateLbgPrefsKey, enabled);
    } catch (_) {}
  }

  static Future<String> getLastAutoCreatedLbgWeek() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_autoCreateLbgLastWeekKey) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> setLastAutoCreatedLbgWeek(String weekStamp) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_autoCreateLbgLastWeekKey, weekStamp);
    } catch (_) {}
  }

  static const String _remarkUsagePrefsKey = 'dnt_sdb_remark_usage_v1';

  static String _normalizeRemarkKey(String text) =>
      text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  /// Ghi nhận mỗi lần giáo viên ký SĐB thành công với một mẫu nhận xét.
  static Future<void> recordRemarkUsage(String remark) async {
    final clean = remark.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty) return;
    final key = _normalizeRemarkKey(clean);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_remarkUsagePrefsKey);
      final Map<String, dynamic> map = (raw != null && raw.isNotEmpty)
          ? Map<String, dynamic>.from(jsonDecode(raw) as Map)
          : <String, dynamic>{};
      final existing = map[key] is Map
          ? Map<String, dynamic>.from(map[key] as Map)
          : <String, dynamic>{};
      final nextCount = ((existing['count'] as num?)?.toInt() ?? 0) + 1;
      map[key] = {'text': clean, 'count': nextCount};
      await prefs.setString(_remarkUsagePrefsKey, jsonEncode(map));
    } catch (_) {}
  }

  /// Trả về danh sách các mẫu nhận xét đã dùng quá [minExclusiveCount] lần (mặc định > 5), sắp xếp giảm dần theo tần suất.
  static Future<List<String>> loadFrequentRemarks({
    int minExclusiveCount = 5,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_remarkUsagePrefsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final entries = <Map<String, dynamic>>[];
      decoded.forEach((_, value) {
        if (value is Map) {
          final text = (value['text'] ?? '').toString().trim();
          final count = (value['count'] as num?)?.toInt() ?? 0;
          if (text.isNotEmpty && count > minExclusiveCount) {
            entries.add({'text': text, 'count': count});
          }
        }
      });
      entries.sort((a, b) => (b['count'] as int).compareTo(a['count'] as int));
      return entries.map((e) => e['text'] as String).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> markSyncedNow() async {
    final now = DateTime.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} '
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    await _storage.setItems({_lastSyncedKey: stamp});
  }

  static String normalizeVn(String input) {
    const withDia =
        'àáảãạăằắẳẵặâầấẩẫậèéẻẽẹêềếểễệìíỉĩịòóỏõọôồốổỗộơờớởỡợùúủũụưừứửữựỳýỷỹỵđ'
        'ÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬÈÉẺẼẸÊỀẾỂỄỆÌÍỈĨỊÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢÙÚỦŨỤƯỪỨỬỮỰỲÝỶỸỴĐ';
    const noDia =
        'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd'
        'AAAAAAAAAAAAAAAAAEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYYD';
    final buf = StringBuffer();
    for (int i = 0; i < input.length; i++) {
      final ch = input[i];
      final idx = withDia.indexOf(ch);
      buf.write(idx >= 0 ? noDia[idx] : ch);
    }
    return buf.toString().toLowerCase().trim();
  }

  static String encodeExportJson(OfflineDashboardData d) => jsonEncode({
        'teacherName': d.teacherName,
        'schoolYear': d.schoolYear,
        'lessonsCount': d.lessons.length,
        'studentsCount': d.students.length,
        'lastSyncedAt': d.lastSyncedAt,
      });
}
