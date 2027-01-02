import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/report_builder_models.dart';
import '../services/report_data_aggregator.dart';
import '../services/report_docx_export_service.dart';
import '../services/timetable_solver_service.dart';

class _ExamTeacher {
  final String id;
  String name;
  String subject;
  String department;
  bool exempt; // Miễn coi thi (BGH, thai sản, nghỉ phép...)
  Set<String> busySessionIds;

  _ExamTeacher({
    required this.id,
    required this.name,
    this.subject = '',
    this.department = '',
    this.exempt = false,
    Set<String>? busySessionIds,
  }) : busySessionIds = Set<String>.from(busySessionIds ?? const {});

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'subject': subject,
        'department': department,
        'exempt': exempt,
        'busySessionIds': busySessionIds.toList(),
      };

  factory _ExamTeacher.fromJson(Map<String, dynamic> j) => _ExamTeacher(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        subject: (j['subject'] ?? '').toString(),
        department: (j['department'] ?? '').toString(),
        exempt: j['exempt'] == true,
        busySessionIds: (j['busySessionIds'] is List)
            ? (j['busySessionIds'] as List).map((e) => e.toString()).toSet()
            : const {},
      );
}

class _ExamSession {
  final String id;
  String dateLabel; // VD: 28/12/2026
  String halfDay; // 'Sáng' | 'Chiều'
  String timeRange; // VD: 07:30 - 09:00
  String subject; // VD: Ngữ văn
  String grades; // VD: Khối 6, 7, 8, 9
  int proctorsPerRoom; // 1 hoặc 2
  int hallProctors; // Số giám thị hành lang (0..4)

  _ExamSession({
    required this.id,
    required this.dateLabel,
    this.halfDay = 'Sáng',
    this.timeRange = '07:30 - 09:00',
    required this.subject,
    this.grades = 'Toàn trường',
    this.proctorsPerRoom = 2,
    this.hallProctors = 1,
  });

  String get displayLabel => '$halfDay $dateLabel • $subject';

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateLabel': dateLabel,
        'halfDay': halfDay,
        'timeRange': timeRange,
        'subject': subject,
        'grades': grades,
        'proctorsPerRoom': proctorsPerRoom,
        'hallProctors': hallProctors,
      };

  factory _ExamSession.fromJson(Map<String, dynamic> j) => _ExamSession(
        id: (j['id'] ?? '').toString(),
        dateLabel: (j['dateLabel'] ?? '').toString(),
        halfDay: (j['halfDay'] ?? 'Sáng').toString(),
        timeRange: (j['timeRange'] ?? '07:30 - 09:00').toString(),
        subject: (j['subject'] ?? '').toString(),
        grades: (j['grades'] ?? 'Toàn trường').toString(),
        proctorsPerRoom: (j['proctorsPerRoom'] as num?)?.toInt() ?? 2,
        hallProctors: (j['hallProctors'] as num?)?.toInt() ?? 1,
      );
}

class _ExamRoomAssign {
  final String roomName;
  String proctor1Id;
  String proctor2Id;

  _ExamRoomAssign({
    required this.roomName,
    this.proctor1Id = '',
    this.proctor2Id = '',
  });

  Map<String, dynamic> toJson() => {
        'roomName': roomName,
        'proctor1Id': proctor1Id,
        'proctor2Id': proctor2Id,
      };

  factory _ExamRoomAssign.fromJson(Map<String, dynamic> j) => _ExamRoomAssign(
        roomName: (j['roomName'] ?? '').toString(),
        proctor1Id: (j['proctor1Id'] ?? '').toString(),
        proctor2Id: (j['proctor2Id'] ?? '').toString(),
      );
}

class _ExamSchedulePlan {
  String title;
  int roomCount;
  String roomPrefix;
  bool avoidSameSubject;
  bool avoidRepeatRoom;
  bool avoidRepeatPair;
  List<_ExamTeacher> teachers;
  List<_ExamSession> sessions;
  Map<String, List<_ExamRoomAssign>> roomAssignments;
  Map<String, List<String>> hallAssignments;
  List<String> solverNotes;

  _ExamSchedulePlan({
    this.title = 'Kỳ kiểm tra cuối học kỳ I năm học 2026 - 2027',
    this.roomCount = 8,
    this.roomPrefix = 'P.',
    this.avoidSameSubject = true,
    this.avoidRepeatRoom = true,
    this.avoidRepeatPair = true,
    List<_ExamTeacher>? teachers,
    List<_ExamSession>? sessions,
    Map<String, List<_ExamRoomAssign>>? roomAssignments,
    Map<String, List<String>>? hallAssignments,
    List<String>? solverNotes,
  })  : teachers = List<_ExamTeacher>.from(teachers ?? const []),
        sessions = List<_ExamSession>.from(sessions ?? const []),
        roomAssignments = Map<String, List<_ExamRoomAssign>>.from(
            roomAssignments ?? const {}),
        hallAssignments =
            Map<String, List<String>>.from(hallAssignments ?? const {}),
        solverNotes = List<String>.from(solverNotes ?? const []);

  Map<String, dynamic> toJson() => {
        'title': title,
        'roomCount': roomCount,
        'roomPrefix': roomPrefix,
        'avoidSameSubject': avoidSameSubject,
        'avoidRepeatRoom': avoidRepeatRoom,
        'avoidRepeatPair': avoidRepeatPair,
        'teachers': teachers.map((e) => e.toJson()).toList(),
        'sessions': sessions.map((e) => e.toJson()).toList(),
        'roomAssignments': roomAssignments.map(
          (k, v) => MapEntry(k, v.map((r) => r.toJson()).toList()),
        ),
        'hallAssignments': hallAssignments,
        'solverNotes': solverNotes,
      };

  factory _ExamSchedulePlan.fromJson(Map<String, dynamic> j) {
    final ra = <String, List<_ExamRoomAssign>>{};
    if (j['roomAssignments'] is Map) {
      (j['roomAssignments'] as Map).forEach((k, v) {
        if (v is List) {
          ra[k.toString()] = [
            for (final item in v)
              if (item is Map)
                _ExamRoomAssign.fromJson(Map<String, dynamic>.from(item)),
          ];
        }
      });
    }
    final ha = <String, List<String>>{};
    if (j['hallAssignments'] is Map) {
      (j['hallAssignments'] as Map).forEach((k, v) {
        if (v is List) {
          ha[k.toString()] = v.map((e) => e.toString()).toList();
        }
      });
    }
    return _ExamSchedulePlan(
      title: (j['title'] ?? 'Kỳ kiểm tra cuối học kỳ I năm học 2026 - 2027')
          .toString(),
      roomCount: (j['roomCount'] as num?)?.toInt() ?? 8,
      roomPrefix: (j['roomPrefix'] ?? 'P.').toString(),
      avoidSameSubject: j['avoidSameSubject'] != false,
      avoidRepeatRoom: j['avoidRepeatRoom'] != false,
      avoidRepeatPair: j['avoidRepeatPair'] != false,
      teachers: (j['teachers'] is List)
          ? [
              for (final e in (j['teachers'] as List))
                if (e is Map)
                  _ExamTeacher.fromJson(Map<String, dynamic>.from(e)),
            ]
          : [],
      sessions: (j['sessions'] is List)
          ? [
              for (final e in (j['sessions'] as List))
                if (e is Map)
                  _ExamSession.fromJson(Map<String, dynamic>.from(e)),
            ]
          : [],
      roomAssignments: ra,
      hallAssignments: ha,
      solverNotes: (j['solverNotes'] is List)
          ? (j['solverNotes'] as List).map((e) => e.toString()).toList()
          : [],
    );
  }
}

class ExamScheduleScreen extends StatefulWidget {
  final int openTrigger;

  const ExamScheduleScreen({super.key, this.openTrigger = 0});

  @override
  State<ExamScheduleScreen> createState() => _ExamScheduleScreenState();
}

class _ExamScheduleScreenState extends State<ExamScheduleScreen>
    with SingleTickerProviderStateMixin {
  static const String _kPrefPlanKey = 'dnt_exam_schedule_plan_v1';

  late final TabController _tabCtrl;
  final TextEditingController _titleCtrl = TextEditingController();
  _ExamSchedulePlan _plan = _ExamSchedulePlan();
  bool _loading = true;
  bool _exporting = false;
  int _seedCounter = 1;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _loadPlan();
  }

  @override
  void didUpdateWidget(covariant ExamScheduleScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && _plan.teachers.isEmpty) {
      _importTeachersFromApp(silent: true);
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPlan() async {
    setState(() => _loading = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kPrefPlanKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map) {
          _plan = _ExamSchedulePlan.fromJson(Map<String, dynamic>.from(dec));
        }
      }
      if (_plan.sessions.isEmpty) {
        _plan.sessions = _buildSampleSessions();
      }
      _titleCtrl.text = _plan.title;
      if (_plan.teachers.isEmpty) {
        await _importTeachersFromApp(silent: true);
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _savePlan() async {
    _plan.title = _titleCtrl.text.trim().isEmpty
        ? _plan.title
        : _titleCtrl.text.trim();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPrefPlanKey, jsonEncode(_plan.toJson()));
  }

  List<_ExamSession> _buildSampleSessions() {
    final now = DateTime.now();
    String fmt(int addDays) {
      final d = now.add(Duration(days: addDays));
      return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
    }

    return [
      _ExamSession(
        id: 'ca_1',
        dateLabel: fmt(1),
        halfDay: 'Sáng',
        timeRange: '07:30 - 09:00',
        subject: 'Ngữ văn',
        grades: 'Khối 6, 7, 8, 9',
        proctorsPerRoom: 2,
        hallProctors: 1,
      ),
      _ExamSession(
        id: 'ca_2',
        dateLabel: fmt(1),
        halfDay: 'Chiều',
        timeRange: '14:00 - 15:00',
        subject: 'Tiếng Anh',
        grades: 'Khối 6, 7, 8, 9',
        proctorsPerRoom: 2,
        hallProctors: 1,
      ),
      _ExamSession(
        id: 'ca_3',
        dateLabel: fmt(2),
        halfDay: 'Sáng',
        timeRange: '07:30 - 09:00',
        subject: 'Toán',
        grades: 'Khối 6, 7, 8, 9',
        proctorsPerRoom: 2,
        hallProctors: 1,
      ),
      _ExamSession(
        id: 'ca_4',
        dateLabel: fmt(2),
        halfDay: 'Chiều',
        timeRange: '14:00 - 15:00',
        subject: 'Khoa học tự nhiên',
        grades: 'Khối 6, 7, 8, 9',
        proctorsPerRoom: 2,
        hallProctors: 1,
      ),
      _ExamSession(
        id: 'ca_5',
        dateLabel: fmt(3),
        halfDay: 'Sáng',
        timeRange: '07:30 - 08:30',
        subject: 'Lịch sử và Địa lí',
        grades: 'Khối 6, 7, 8, 9',
        proctorsPerRoom: 2,
        hallProctors: 1,
      ),
      _ExamSession(
        id: 'ca_6',
        dateLabel: fmt(3),
        halfDay: 'Chiều',
        timeRange: '14:00 - 14:45',
        subject: 'GDCD & Tin học',
        grades: 'Khối 6, 7, 8, 9',
        proctorsPerRoom: 1,
        hallProctors: 1,
      ),
    ];
  }

  /// Tự động lấy danh sách GV từ TKB Builder hoặc Lương & Chế độ
  Future<void> _importTeachersFromApp({bool silent = false}) async {
    final imported = <_ExamTeacher>[];
    final seenNames = <String>{};

    // Nguồn 1: TKB Builder (có sẵn môn dạy chính & chức vụ BGH)
    try {
      final batches = await TimetableSolverService.loadBatches();
      final draft = await TimetableSolverService.loadDraft();
      final batch = batches.isNotEmpty
          ? batches.firstWhere((b) => b.isApplied, orElse: () => batches.first)
          : draft;
      if (batch != null) {
        if (batch.classes.isNotEmpty && _plan.roomCount == 8) {
          _plan.roomCount = batch.classes.length;
        }
        for (final t in batch.teachers) {
          if (t.isPlaceholder || t.name.trim().isEmpty) continue;
          final key = t.name.trim().toLowerCase();
          if (!seenNames.add(key)) continue;
          final isBgh =
              t.schoolRole == 'principal' || t.schoolRole == 'vice_principal';
          imported.add(_ExamTeacher(
            id: 'gv_${imported.length + 1}_${t.id}',
            name: t.name.trim(),
            subject: t.mainSubject.trim(),
            department: t.department.trim(),
            exempt: isBgh,
          ));
        }
      }
    } catch (_) {}

    // Nguồn 2: Lương & Chế độ (bổ sung nếu chưa có trong TKB)
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('salary_allowance_staff_cache_v1');
      if (raw != null && raw.trim().isNotEmpty) {
        final dec = jsonDecode(raw);
        if (dec is Map && dec['staff'] is List) {
          for (final e in (dec['staff'] as List)) {
            if (e is! Map) continue;
            final name = (e['name'] ?? e['hoTen'] ?? '').toString().trim();
            if (name.isEmpty) continue;
            final key = name.toLowerCase();
            if (!seenNames.add(key)) continue;
            final pos = (e['position'] ?? e['chucVu'] ?? '').toString().toLowerCase();
            final isBghOrStaff = pos.contains('hiệu trưởng') ||
                pos.contains('kế toán') ||
                pos.contains('y tế') ||
                pos.contains('bảo vệ');
            imported.add(_ExamTeacher(
              id: 'gv_${imported.length + 1}',
              name: name,
              subject: (e['department'] ?? e['toChuyenMon'] ?? '').toString().trim(),
              department: (e['department'] ?? e['toChuyenMon'] ?? '').toString().trim(),
              exempt: isBghOrStaff,
            ));
          }
        }
      }
    } catch (_) {}

    if (imported.isNotEmpty) {
      setState(() {
        _plan.teachers = imported;
      });
      await _savePlan();
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Đã lấy ${imported.length} giáo viên từ dữ liệu nhà trường (tự đánh dấu miễn coi thi với BGH).'),
          ),
        );
      }
    } else if (!silent && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Chưa có danh sách GV trong TKB/Lương. Bạn có thể bấm "+ Thêm GV" để nhập nhanh.'),
        ),
      );
    }
  }

  /// So khớp môn dạy của GV có trùng môn thi của ca hay không
  bool _isSameSubject(String teacherSubj, String examSubj) {
    final a = teacherSubj.trim().toLowerCase();
    final b = examSubj.trim().toLowerCase();
    if (a.isEmpty || b.isEmpty) return false;
    if (a == b || a.contains(b) || b.contains(a)) return true;
    // Map môn tích hợp THCS
    if (b.contains('khoa học tự nhiên') || b.contains('khtn')) {
      if (a.contains('lý') ||
          a.contains('lí') ||
          a.contains('hóa') ||
          a.contains('hoá') ||
          a.contains('sinh')) {
        return true;
      }
    }
    if (b.contains('lịch sử') || b.contains('địa')) {
      if (a.contains('sử') || a.contains('địa')) return true;
    }
    if (b.contains('văn') && a.contains('văn')) return true;
    if (b.contains('toán') && a.contains('toán')) return true;
    if (b.contains('anh') && a.contains('anh')) return true;
    if (b.contains('tin') && a.contains('tin')) return true;
    return false;
  }

  /// Thuật toán xếp lịch coi thi công bằng, chéo môn, xoay vòng phòng & cặp giám thị
  Future<void> _solveExamSchedule() async {
    final eligibleAll = _plan.teachers.where((t) => !t.exempt).toList();
    if (eligibleAll.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cần ít nhất 1 giáo viên không miễn coi thi để xếp lịch.'),
        ),
      );
      return;
    }
    if (_plan.sessions.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng thêm ít nhất 1 ca thi.')),
      );
      return;
    }

    final rng = Random(DateTime.now().millisecondsSinceEpoch + _seedCounter++);
    final totalCount = <String, int>{for (final t in eligibleAll) t.id: 0};
    final gt1Count = <String, int>{for (final t in eligibleAll) t.id: 0};
    final gt2Count = <String, int>{for (final t in eligibleAll) t.id: 0};
    final hallCount = <String, int>{for (final t in eligibleAll) t.id: 0};
    final visitedRooms = <String, Set<String>>{
      for (final t in eligibleAll) t.id: <String>{},
    };
    final pairedWith = <String, Set<String>>{
      for (final t in eligibleAll) t.id: <String>{},
    };

    final newRoomAssign = <String, List<_ExamRoomAssign>>{};
    final newHallAssign = <String, List<String>>{};
    final notes = <String>[];
    int sameSubjViolations = 0;
    int repeatRoomViolations = 0;
    int repeatPairViolations = 0;

    final roomNames = [
      for (int r = 1; r <= _plan.roomCount; r++)
        '${_plan.roomPrefix}${r.toString().padLeft(2, '0')}',
    ];

    for (final sess in _plan.sessions) {
      final usedInSession = <String>{};
      final pool = eligibleAll
          .where((t) => !t.busySessionIds.contains(sess.id))
          .toList();
      final needed = _plan.roomCount * sess.proctorsPerRoom + sess.hallProctors;
      if (pool.length < needed) {
        notes.add(
          'Ca "${sess.displayLabel}": cần $needed giám thị nhưng chỉ có ${pool.length} GV khả dụng (thiếu ${needed - pool.length}).',
        );
      }

      String pickBest({
        required String role, // 'gt1' | 'gt2' | 'hall'
        String? roomName,
        String? partnerId,
      }) {
        final candidates =
            pool.where((t) => !usedInSession.contains(t.id)).toList();
        if (candidates.isEmpty) return '';

        _ExamTeacher? best;
        double bestScore = -1e18;

        for (final t in candidates) {
          double score = 0;
          // 1. Cân bằng tuyệt đối tổng số ca
          score -= (totalCount[t.id] ?? 0) * 1000.0;
          // 2. Cân bằng vai trò GT1 / GT2 / Hành lang
          if (role == 'gt1') score -= (gt1Count[t.id] ?? 0) * 80.0;
          if (role == 'gt2') score -= (gt2Count[t.id] ?? 0) * 80.0;
          if (role == 'hall') score -= (hallCount[t.id] ?? 0) * 120.0;
          // 3. Chéo môn thi (tránh GV coi đúng môn mình dạy)
          if (_plan.avoidSameSubject && _isSameSubject(t.subject, sess.subject)) {
            score -= role == 'hall' ? 600.0 : 5000.0;
          }
          // 4. Không lặp lại phòng thi
          if (_plan.avoidRepeatRoom &&
              roomName != null &&
              (visitedRooms[t.id]?.contains(roomName) ?? false)) {
            score -= 320.0;
          }
          // 5. Không lặp lại cặp giám thị
          if (_plan.avoidRepeatPair &&
              partnerId != null &&
              partnerId.isNotEmpty &&
              (pairedWith[t.id]?.contains(partnerId) ?? false)) {
            score -= 260.0;
          }
          // 6. Xoay vòng ngẫu nhiên nhẹ giữa các ứng viên đồng điểm
          score += rng.nextDouble() * 15.0;

          if (score > bestScore) {
            bestScore = score;
            best = t;
          }
        }

        if (best == null) return '';
        usedInSession.add(best.id);
        totalCount[best.id] = (totalCount[best.id] ?? 0) + 1;
        if (role == 'gt1') gt1Count[best.id] = (gt1Count[best.id] ?? 0) + 1;
        if (role == 'gt2') gt2Count[best.id] = (gt2Count[best.id] ?? 0) + 1;
        if (role == 'hall') hallCount[best.id] = (hallCount[best.id] ?? 0) + 1;

        if (_plan.avoidSameSubject &&
            role != 'hall' &&
            _isSameSubject(best.subject, sess.subject)) {
          sameSubjViolations++;
        }
        if (roomName != null) {
          if (visitedRooms[best.id]!.contains(roomName)) {
            repeatRoomViolations++;
          }
          visitedRooms[best.id]!.add(roomName);
        }
        if (partnerId != null && partnerId.isNotEmpty) {
          if (pairedWith[best.id]!.contains(partnerId)) {
            repeatPairViolations++;
          }
          pairedWith[best.id]!.add(partnerId);
          pairedWith[partnerId]?.add(best.id);
        }
        return best.id;
      }

      final roomList = <_ExamRoomAssign>[];
      for (final rName in roomNames) {
        final gt1 = pickBest(role: 'gt1', roomName: rName);
        final gt2 = sess.proctorsPerRoom >= 2
            ? pickBest(role: 'gt2', roomName: rName, partnerId: gt1)
            : '';
        roomList.add(_ExamRoomAssign(
          roomName: rName,
          proctor1Id: gt1,
          proctor2Id: gt2,
        ));
      }
      newRoomAssign[sess.id] = roomList;

      final halls = <String>[];
      for (int h = 0; h < sess.hallProctors; h++) {
        final hid = pickBest(role: 'hall');
        if (hid.isNotEmpty) halls.add(hid);
      }
      newHallAssign[sess.id] = halls;
    }

    final counts = totalCount.values.toList();
    final minC = counts.isEmpty ? 0 : counts.reduce(min);
    final maxC = counts.isEmpty ? 0 : counts.reduce(max);
    notes.insert(
      0,
      'Cân bằng ca coi thi: $minC – $maxC ca/GV (chênh lệch ${maxC - minC}) • Trùng môn: $sameSubjViolations • Lặp phòng: $repeatRoomViolations • Lặp cặp GT: $repeatPairViolations.',
    );

    setState(() {
      _plan.roomAssignments = newRoomAssign;
      _plan.hallAssignments = newHallAssign;
      _plan.solverNotes = notes;
    });
    await _savePlan();
    if (!mounted) return;
    _tabCtrl.animateTo(2);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(notes.first)),
    );
  }

  String _teacherName(String id) {
    if (id.isEmpty) return '— (Thiếu GV)';
    for (final t in _plan.teachers) {
      if (t.id == id) return t.name;
    }
    return id;
  }

  Map<String, ({int gt1, int gt2, int hall})> _computeFairnessStats() {
    final stats = <String, ({int gt1, int gt2, int hall})>{
      for (final t in _plan.teachers) t.id: (gt1: 0, gt2: 0, hall: 0),
    };
    for (final list in _plan.roomAssignments.values) {
      for (final r in list) {
        if (r.proctor1Id.isNotEmpty && stats.containsKey(r.proctor1Id)) {
          final cur = stats[r.proctor1Id]!;
          stats[r.proctor1Id] = (gt1: cur.gt1 + 1, gt2: cur.gt2, hall: cur.hall);
        }
        if (r.proctor2Id.isNotEmpty && stats.containsKey(r.proctor2Id)) {
          final cur = stats[r.proctor2Id]!;
          stats[r.proctor2Id] = (gt1: cur.gt1, gt2: cur.gt2 + 1, hall: cur.hall);
        }
      }
    }
    for (final halls in _plan.hallAssignments.values) {
      for (final hid in halls) {
        if (hid.isNotEmpty && stats.containsKey(hid)) {
          final cur = stats[hid]!;
          stats[hid] = (gt1: cur.gt1, gt2: cur.gt2, hall: cur.hall + 1);
        }
      }
    }
    return stats;
  }

  /// Xuất file Word (.docx) chuẩn Nghị định 30/2020/NĐ-CP cho Lịch phân công coi thi
  Future<void> _exportWordDocx() async {
    if (_plan.roomAssignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Hãy bấm "Xếp lịch coi thi tự động" trước khi xuất file.')),
      );
      return;
    }
    setState(() => _exporting = true);
    try {
      final baseHeader = await ReportDataAggregator.loadDefaultHeader();
      final header = baseHeader.copyWith(
        titleType: 'LỊCH PHÂN CÔNG COI THI',
        extractTitle: _plan.title,
        reportDate: DateTime.now(),
        signerAuthority: 'CHỦ TỊCH HỘI ĐỒNG COI THI\nHIỆU TRƯỞNG',
        kinhGui: const [],
        noiNhan: const [
          'Các tổ chuyên môn, GV coi thi (để thực hiện)',
          'Lưu: VT, Hội đồng coi thi',
        ],
      );

      final sections = <ReportSectionDraft>[];
      // Mục I: Bảng phân công theo từng ca thi
      final sessionTables = <ReportTableData>[];
      for (int i = 0; i < _plan.sessions.length; i++) {
        final s = _plan.sessions[i];
        final rooms = _plan.roomAssignments[s.id] ?? const [];
        final halls = _plan.hallAssignments[s.id] ?? const [];
        final rows = <List<String>>[
          for (final r in rooms)
            [
              r.roomName,
              _teacherName(r.proctor1Id),
              if (s.proctorsPerRoom >= 2) _teacherName(r.proctor2Id),
              '',
            ],
        ];
        final hallNames = halls.map(_teacherName).join(', ');
        sessionTables.add(ReportTableData(
          title:
              'Ca ${i + 1}: ${s.halfDay} ${s.dateLabel} (${s.timeRange}) — Môn: ${s.subject} (${s.grades})',
          headers: s.proctorsPerRoom >= 2
              ? const ['Phòng', 'Giám thị 1', 'Giám thị 2', 'Ký nhận']
              : const ['Phòng', 'Giám thị coi thi', 'Ký nhận'],
          rows: rows,
          colWeights: s.proctorsPerRoom >= 2
              ? const [14, 34, 34, 18]
              : const [18, 56, 26],
          numericCols: const {0},
          footnote: hallNames.isNotEmpty
              ? 'Giám thị hành lang: $hallNames.'
              : '',
        ));
      }
      sections.add(ReportSectionDraft(
        id: 'exam_sec_1',
        heading: 'I. PHÂN CÔNG GIÁM THỊ COI THI THEO TỪNG CA THI',
        body:
            '- Đề nghị các đồng chí giám thị có mặt tại phòng Hội đồng trước giờ phát đề ít nhất 15 phút để nhận đề thi, giấy thi và phổ biến quy chế.\n- Nghiêm túc thực hiện coi thi khách quan, đúng quy chế; không tự ý đổi ca khi chưa có sự đồng ý của Chủ tịch Hội đồng coi thi.',
        tables: sessionTables,
      ));

      // Mục II: Bảng tổng hợp số ca coi thi từng GV (minh bạch & công bằng)
      final stats = _computeFairnessStats();
      final activeTeachers = _plan.teachers.where((t) => !t.exempt).toList();
      final statRows = <List<String>>[];
      int stt = 1;
      for (final t in activeTeachers) {
        final st = stats[t.id] ?? (gt1: 0, gt2: 0, hall: 0);
        final tot = st.gt1 + st.gt2 + st.hall;
        statRows.add([
          '$stt',
          t.name,
          t.subject.isEmpty ? '—' : t.subject,
          '${st.gt1}',
          '${st.gt2}',
          '${st.hall}',
          '$tot',
        ]);
        stt++;
      }
      sections.add(ReportSectionDraft(
        id: 'exam_sec_2',
        heading: 'II. BẢNG TỔNG HỢP SỐ CA COI THI CỦA GIÁO VIÊN',
        body: _plan.solverNotes.isNotEmpty ? '- ${_plan.solverNotes.first}' : '',
        tables: [
          ReportTableData(
            title: 'Tổng hợp cân bằng số ca coi thi toàn kỳ',
            headers: const [
              'STT',
              'Họ và tên GV',
              'Môn dạy',
              'GT1',
              'GT2',
              'H.Lang',
              'Tổng',
            ],
            rows: statRows,
            colWeights: const [8, 30, 22, 10, 10, 10, 10],
            numericCols: const {0, 3, 4, 5, 6},
          ),
        ],
      ));

      final draft = SavedReportDraft(
        id: 'exam_docx_${DateTime.now().millisecondsSinceEpoch}',
        templateId: 'exam_schedule',
        roleGroup: ReportRoleGroup.bgh,
        name: 'Lich_coi_thi_${_plan.title}',
        header: header,
        openingParagraph:
            'Căn cứ kế hoạch kiểm tra, đánh giá định kỳ của nhà trường, Hội đồng coi thi thông báo lịch phân công giám thị coi thi như sau:',
        sections: sections,
        closingParagraph:
            'Yêu cầu các đồng chí cán bộ, giáo viên được phân công nghiêm túc triển khai thực hiện./.',
      );

      await ReportDocxExportService.exportReportDocx(draft);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Lỗi xuất Word: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _copyForZalo() async {
    if (_plan.roomAssignments.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Chưa có lịch coi thi để sao chép.')),
      );
      return;
    }
    final sb = StringBuffer();
    sb.writeln('📋 LỊCH PHÂN CÔNG COI THI');
    sb.writeln(_plan.title);
    sb.writeln('');
    for (int i = 0; i < _plan.sessions.length; i++) {
      final s = _plan.sessions[i];
      final rooms = _plan.roomAssignments[s.id] ?? const [];
      final halls = _plan.hallAssignments[s.id] ?? const [];
      sb.writeln(
          '▶ Ca ${i + 1}: ${s.halfDay} ${s.dateLabel} (${s.timeRange}) - Môn ${s.subject}');
      for (final r in rooms) {
        final gt2Part =
            s.proctorsPerRoom >= 2 ? ' | GT2: ${_teacherName(r.proctor2Id)}' : '';
        sb.writeln('  • ${r.roomName}: GT1: ${_teacherName(r.proctor1Id)}$gt2Part');
      }
      if (halls.isNotEmpty) {
        sb.writeln('  • Hành lang: ${halls.map(_teacherName).join(', ')}');
      }
      sb.writeln('');
    }
    await Clipboard.setData(ClipboardData(text: sb.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Đã sao chép lịch coi thi gửi Zalo.')),
    );
  }

  Future<void> _showAddTeacherDialog() async {
    final nameCtrl = TextEditingController();
    final subjCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Thêm giáo viên coi thi'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Họ và tên giáo viên',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: subjCtrl,
              decoration: const InputDecoration(
                labelText: 'Môn giảng dạy (để tránh coi đúng môn)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Thêm'),
          ),
        ],
      ),
    );
    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      setState(() {
        _plan.teachers.add(_ExamTeacher(
          id: 'gv_${DateTime.now().millisecondsSinceEpoch}',
          name: nameCtrl.text.trim(),
          subject: subjCtrl.text.trim(),
        ));
      });
      await _savePlan();
    }
    nameCtrl.dispose();
    subjCtrl.dispose();
  }

  Future<void> _showSessionDialog({_ExamSession? existing}) async {
    final dateCtrl = TextEditingController(text: existing?.dateLabel ?? '30/12/2026');
    final timeCtrl = TextEditingController(text: existing?.timeRange ?? '07:30 - 09:00');
    final subjCtrl = TextEditingController(text: existing?.subject ?? '');
    final gradesCtrl = TextEditingController(text: existing?.grades ?? 'Khối 6, 7, 8, 9');
    String halfDay = existing?.halfDay ?? 'Sáng';
    int proctors = existing?.proctorsPerRoom ?? 2;
    int halls = existing?.hallProctors ?? 1;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Thêm ca thi' : 'Sửa ca thi'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: subjCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Môn thi (VD: Toán, Ngữ văn...)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: dateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ngày thi',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    DropdownButton<String>(
                      value: (halfDay == 'Sáng' || halfDay == 'Chiều') ? halfDay : 'Sáng',
                      items: const [
                        DropdownMenuItem(value: 'Sáng', child: Text('Sáng')),
                        DropdownMenuItem(value: 'Chiều', child: Text('Chiều')),
                      ],
                      onChanged: (v) => setD(() => halfDay = v ?? 'Sáng'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: timeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Giờ thi',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: gradesCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Khối dự thi',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('GT/phòng:', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text('1 GT'),
                      selected: proctors == 1,
                      onSelected: (_) => setD(() => proctors = 1),
                    ),
                    const SizedBox(width: 6),
                    ChoiceChip(
                      label: const Text('2 GT'),
                      selected: proctors == 2,
                      onSelected: (_) => setD(() => proctors = 2),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Text('Hành lang:', style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 8),
                    for (final h in [0, 1, 2, 3])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: ChoiceChip(
                          label: Text('$h'),
                          selected: halls == h,
                          onSelected: (_) => setD(() => halls = h),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Lưu'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && subjCtrl.text.trim().isNotEmpty) {
      setState(() {
        if (existing != null) {
          existing.dateLabel = dateCtrl.text.trim();
          existing.halfDay = halfDay;
          existing.timeRange = timeCtrl.text.trim();
          existing.subject = subjCtrl.text.trim();
          existing.grades = gradesCtrl.text.trim();
          existing.proctorsPerRoom = proctors;
          existing.hallProctors = halls;
        } else {
          _plan.sessions.add(_ExamSession(
            id: 'ca_${DateTime.now().millisecondsSinceEpoch}',
            dateLabel: dateCtrl.text.trim(),
            halfDay: halfDay,
            timeRange: timeCtrl.text.trim(),
            subject: subjCtrl.text.trim(),
            grades: gradesCtrl.text.trim(),
            proctorsPerRoom: proctors,
            hallProctors: halls,
          ));
        }
      });
      await _savePlan();
    }
    dateCtrl.dispose();
    timeCtrl.dispose();
    subjCtrl.dispose();
    gradesCtrl.dispose();
  }

  /// Cho phép BGH chạm trực tiếp vào ô giám thị để đổi tay nếu cần
  Future<void> _pickManualProctor(
    String sessionId,
    _ExamRoomAssign room,
    bool isGt1,
  ) async {
    final active = _plan.teachers.where((t) => !t.exempt).toList();
    final picked = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                'Chọn ${isGt1 ? "Giám thị 1" : "Giám thị 2"} cho ${room.roomName}',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: active.length,
                itemBuilder: (_, idx) {
                  final t = active[idx];
                  return ListTile(
                    dense: true,
                    title: Text(t.name),
                    subtitle: t.subject.isNotEmpty ? Text(t.subject) : null,
                    onTap: () => Navigator.pop(ctx, t.id),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) {
      setState(() {
        if (isGt1) {
          room.proctor1Id = picked;
        } else {
          room.proctor2Id = picked;
        }
      });
      await _savePlan();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final activeCount = _plan.teachers.where((t) => !t.exempt).length;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    return Column(
      children: [
        // Thanh tiêu đề & hành động nhanh
        Container(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: cs.primary.withValues(alpha: 0.10),
            border: Border.all(color: cs.primary.withValues(alpha: 0.28)),
          ),
          child: Row(
            children: [
              Icon(Icons.assignment_ind_rounded, color: cs.primary, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Xếp lịch coi thi thông minh (BGH)',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    Text(
                      '${_plan.roomCount} phòng • ${_plan.sessions.length} ca thi • $activeCount/${_plan.teachers.length} GV coi thi',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                label: const Text('Xếp lịch', style: TextStyle(fontSize: 12.5)),
                onPressed: _solveExamSchedule,
              ),
            ],
          ),
        ),

        TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelStyle:
              const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
          tabs: [
            Tab(text: 'Cấu hình & Ca (${_plan.sessions.length})'),
            Tab(text: 'Giáo viên ($activeCount)'),
            const Tab(text: 'Bảng phân công'),
            const Tab(text: 'Công bằng'),
          ],
        ),

        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildConfigAndSessionsTab(),
              _buildTeachersTab(),
              _buildAssignmentsTab(),
              _buildFairnessTab(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConfigAndSessionsTab() {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _titleCtrl,
                  onChanged: (_) => _savePlan(),
                  decoration: const InputDecoration(
                    labelText: 'Tên kỳ thi / kiểm tra',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text(
                      'Số phòng thi:',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline_rounded),
                      onPressed: _plan.roomCount > 1
                          ? () {
                              setState(() => _plan.roomCount--);
                              _savePlan();
                            }
                          : null,
                    ),
                    Text(
                      '${_plan.roomCount} phòng',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: cs.primary,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline_rounded),
                      onPressed: _plan.roomCount < 60
                          ? () {
                              setState(() => _plan.roomCount++);
                              _savePlan();
                            }
                          : null,
                    ),
                  ],
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Tránh xếp GV coi đúng môn giảng dạy'),
                  value: _plan.avoidSameSubject,
                  onChanged: (v) {
                    setState(() => _plan.avoidSameSubject = v);
                    _savePlan();
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Không xếp trùng phòng thi giữa các ca'),
                  value: _plan.avoidRepeatRoom,
                  onChanged: (v) {
                    setState(() => _plan.avoidRepeatRoom = v);
                    _savePlan();
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Xoay vòng cặp GT1 – GT2 (tránh lặp cặp)'),
                  value: _plan.avoidRepeatPair,
                  onChanged: (v) {
                    setState(() => _plan.avoidRepeatPair = v);
                    _savePlan();
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            const Text(
              'Danh sách Ca thi',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
            const Spacer(),
            TextButton.icon(
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Thêm ca thi'),
              onPressed: () => _showSessionDialog(),
            ),
          ],
        ),
        for (int i = 0; i < _plan.sessions.length; i++) ...[
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              onTap: () => _showSessionDialog(existing: _plan.sessions[i]),
              leading: CircleAvatar(
                backgroundColor: cs.primary.withValues(alpha: 0.14),
                child: Text(
                  'C${i + 1}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                    color: cs.primary,
                  ),
                ),
              ),
              title: Text(
                '${_plan.sessions[i].subject} (${_plan.sessions[i].grades})',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: Text(
                '${_plan.sessions[i].halfDay} ${_plan.sessions[i].dateLabel} • ${_plan.sessions[i].timeRange}\n'
                '${_plan.sessions[i].proctorsPerRoom} GT/phòng • ${_plan.sessions[i].hallProctors} hành lang',
                style: const TextStyle(fontSize: 11.5),
              ),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                onPressed: () {
                  setState(() => _plan.sessions.removeAt(i));
                  _savePlan();
                },
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTeachersTab() {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.download_rounded, size: 17),
                  label: const Text('Lấy từ TKB / Lương',
                      style: TextStyle(fontSize: 12)),
                  onPressed: () => _importTeachersFromApp(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.person_add_rounded, size: 17),
                label: const Text('Thêm GV', style: TextStyle(fontSize: 12)),
                onPressed: _showAddTeacherDialog,
              ),
            ],
          ),
        ),
        Expanded(
          child: _plan.teachers.isEmpty
              ? Center(
                  child: Text(
                    'Chưa có giáo viên nào. Hãy bấm "Lấy từ TKB / Lương" hoặc "Thêm GV".',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                  itemCount: _plan.teachers.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                  itemBuilder: (_, idx) {
                    final t = _plan.teachers[idx];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: ListTile(
                        dense: true,
                        leading: Checkbox(
                          value: !t.exempt,
                          onChanged: (v) {
                            setState(() => t.exempt = !(v ?? true));
                            _savePlan();
                          },
                        ),
                        title: Text(
                          t.name,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            decoration:
                                t.exempt ? TextDecoration.lineThrough : null,
                          ),
                        ),
                        subtitle: Text(
                          t.exempt
                              ? 'Miễn coi thi${t.subject.isNotEmpty ? " • ${t.subject}" : ""}'
                              : (t.subject.isNotEmpty
                                  ? 'Môn: ${t.subject}'
                                  : 'Tham gia coi thi'),
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: IconButton(
                          icon:
                              const Icon(Icons.delete_outline_rounded, size: 19),
                          onPressed: () {
                            setState(() => _plan.teachers.removeAt(idx));
                            _savePlan();
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAssignmentsTab() {
    final cs = Theme.of(context).colorScheme;
    if (_plan.roomAssignments.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.event_note_rounded,
                  size: 46, color: cs.onSurfaceVariant.withValues(alpha: 0.5)),
              const SizedBox(height: 10),
              const Text(
                'Chưa xếp lịch coi thi',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                'Bấm nút "Xếp lịch" ở góc trên để tự động phân công công bằng, chéo môn và xoay vòng phòng thi.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                icon: const Icon(Icons.auto_fix_high_rounded),
                label: const Text('Xếp lịch coi thi tự động'),
                onPressed: _solveExamSchedule,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy Zalo', style: TextStyle(fontSize: 12)),
                  onPressed: _copyForZalo,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  icon: _exporting
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: cs.onPrimary),
                        )
                      : const Icon(Icons.description_rounded, size: 16),
                  label: Text(
                    _exporting ? 'Đang xuất...' : 'Xuất Word (.docx chuẩn NĐ 30)',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: _exporting ? null : _exportWordDocx,
                ),
              ),
            ],
          ),
        ),
        if (_plan.solverNotes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _plan.solverNotes.join('\n'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: cs.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
            itemCount: _plan.sessions.length,
            itemBuilder: (_, idx) {
              final s = _plan.sessions[idx];
              final rooms = _plan.roomAssignments[s.id] ?? const [];
              final halls = _plan.hallAssignments[s.id] ?? const [];
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ca ${idx + 1}: ${s.subject} • ${s.halfDay} ${s.dateLabel} (${s.timeRange})',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final r in rooms)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 46,
                                child: Text(
                                  r.roomName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: InkWell(
                                  onTap: () =>
                                      _pickManualProctor(s.id, r, true),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: cs.surfaceContainerHighest
                                          .withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'GT1: ${_teacherName(r.proctor1Id)}',
                                      style: const TextStyle(fontSize: 11.5),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                              if (s.proctorsPerRoom >= 2) ...[
                                const SizedBox(width: 6),
                                Expanded(
                                  child: InkWell(
                                    onTap: () =>
                                        _pickManualProctor(s.id, r, false),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: cs.surfaceContainerHighest
                                            .withValues(alpha: 0.45),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'GT2: ${_teacherName(r.proctor2Id)}',
                                        style: const TextStyle(fontSize: 11.5),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      if (halls.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Giám thị hành lang: ${halls.map(_teacherName).join(', ')}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontStyle: FontStyle.italic,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFairnessTab() {
    final cs = Theme.of(context).colorScheme;
    final stats = _computeFairnessStats();
    final active = _plan.teachers.where((t) => !t.exempt).toList();
    if (active.isEmpty) {
      return Center(
        child: Text(
          'Chưa có dữ liệu thống kê.',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      itemCount: active.length,
      separatorBuilder: (_, __) => const SizedBox(height: 6),
      itemBuilder: (_, idx) {
        final t = active[idx];
        final st = stats[t.id] ?? (gt1: 0, gt2: 0, hall: 0);
        final tot = st.gt1 + st.gt2 + st.hall;
        return Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            dense: true,
            leading: CircleAvatar(
              backgroundColor: cs.primary.withValues(alpha: 0.14),
              child: Text(
                '$tot',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                ),
              ),
            ),
            title: Text(
              t.name,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            subtitle: Text(
              'GT1: ${st.gt1} • GT2: ${st.gt2} • Hành lang: ${st.hall}${t.subject.isNotEmpty ? " • ${t.subject}" : ""}',
              style: const TextStyle(fontSize: 11.5),
            ),
          ),
        );
      },
    );
  }
}
