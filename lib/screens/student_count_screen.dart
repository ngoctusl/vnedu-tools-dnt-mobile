import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/background_permission_service.dart';
import '../services/daily_reminder_service.dart';
import '../services/extension_storage_service.dart';
import '../services/face_recognition_service.dart';
import '../services/offline_cache_service.dart';

class _StudentCountRecord {
  final String id;
  final String className;
  final int totalRoster;
  final int detectedCount;
  final int manualAdded;
  final int manualRemoved;
  final int finalCount;
  final int absentCount;
  final int timestampMs;

  const _StudentCountRecord({
    required this.id,
    required this.className,
    required this.totalRoster,
    required this.detectedCount,
    required this.manualAdded,
    required this.manualRemoved,
    required this.finalCount,
    required this.absentCount,
    required this.timestampMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'className': className,
        'totalRoster': totalRoster,
        'detectedCount': detectedCount,
        'manualAdded': manualAdded,
        'manualRemoved': manualRemoved,
        'finalCount': finalCount,
        'absentCount': absentCount,
        'timestampMs': timestampMs,
      };

  static _StudentCountRecord fromJson(Map<String, dynamic> m) {
    final ts = (m['timestampMs'] is num)
        ? (m['timestampMs'] as num).toInt()
        : DateTime.now().millisecondsSinceEpoch;
    return _StudentCountRecord(
      id: (m['id'] ?? '$ts').toString(),
      className: (m['className'] ?? '').toString(),
      totalRoster: (m['totalRoster'] is num) ? (m['totalRoster'] as num).toInt() : 0,
      detectedCount: (m['detectedCount'] is num) ? (m['detectedCount'] as num).toInt() : 0,
      manualAdded: (m['manualAdded'] is num) ? (m['manualAdded'] as num).toInt() : 0,
      manualRemoved: (m['manualRemoved'] is num) ? (m['manualRemoved'] as num).toInt() : 0,
      finalCount: (m['finalCount'] is num) ? (m['finalCount'] as num).toInt() : 0,
      absentCount: (m['absentCount'] is num) ? (m['absentCount'] as num).toInt() : 0,
      timestampMs: ts,
    );
  }
}

class _FaceRecognizedItem {
  final String hoTen;
  final String lop;
  final double score;
  final int scannedAtMs;
  final bool manualAssigned;

  const _FaceRecognizedItem({
    required this.hoTen,
    required this.lop,
    required this.score,
    required this.scannedAtMs,
    this.manualAssigned = false,
  });

  Map<String, dynamic> toJson() => {
        'hoTen': hoTen,
        'lop': lop,
        'score': score,
        'scannedAtMs': scannedAtMs,
        'manualAssigned': manualAssigned,
      };

  static _FaceRecognizedItem fromJson(Map<String, dynamic> m) =>
      _FaceRecognizedItem(
        hoTen: (m['hoTen'] ?? '').toString().trim(),
        lop: (m['lop'] ?? '').toString().trim(),
        score: (m['score'] is num) ? (m['score'] as num).toDouble() : 0.0,
        scannedAtMs: (m['scannedAtMs'] is num)
            ? (m['scannedAtMs'] as num).toInt()
            : DateTime.now().millisecondsSinceEpoch,
        manualAssigned: m['manualAssigned'] == true,
      );
}

class _FaceUnknownItem {
  final String id;
  final String imagePath;
  final int detectedAtMs;

  const _FaceUnknownItem({
    required this.id,
    required this.imagePath,
    required this.detectedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'imagePath': imagePath,
        'detectedAtMs': detectedAtMs,
      };

  static _FaceUnknownItem fromJson(Map<String, dynamic> m) => _FaceUnknownItem(
        id: (m['id'] ?? '').toString(),
        imagePath: (m['imagePath'] ?? '').toString(),
        detectedAtMs: (m['detectedAtMs'] is num)
            ? (m['detectedAtMs'] as num).toInt()
            : DateTime.now().millisecondsSinceEpoch,
      );
}

class _FaceAttendanceSession {
  final String className;
  final int totalRoster;
  final int timestampMs;
  final List<_FaceRecognizedItem> recognized;
  final List<_FaceUnknownItem> unknownFaces;
  final List<String> rosterNames;
  final Map<String, String> statusByName; // hoTen -> '' (Có mặt), 'P', 'K'

  const _FaceAttendanceSession({
    required this.className,
    required this.totalRoster,
    required this.timestampMs,
    required this.recognized,
    required this.unknownFaces,
    required this.rosterNames,
    required this.statusByName,
  });

  Map<String, dynamic> toJson() => {
        'className': className,
        'totalRoster': totalRoster,
        'timestampMs': timestampMs,
        'recognized': recognized.map((e) => e.toJson()).toList(),
        'unknownFaces': unknownFaces.map((e) => e.toJson()).toList(),
        'rosterNames': rosterNames,
        'statusByName': statusByName,
      };

  static _FaceAttendanceSession fromJson(Map<String, dynamic> m) {
    final rec = <_FaceRecognizedItem>[];
    if (m['recognized'] is List) {
      for (final x in (m['recognized'] as List)) {
        if (x is Map) {
          rec.add(_FaceRecognizedItem.fromJson(Map<String, dynamic>.from(x)));
        }
      }
    }
    final unk = <_FaceUnknownItem>[];
    if (m['unknownFaces'] is List) {
      for (final x in (m['unknownFaces'] as List)) {
        if (x is Map) {
          unk.add(_FaceUnknownItem.fromJson(Map<String, dynamic>.from(x)));
        }
      }
    }
    final rNames = <String>[];
    if (m['rosterNames'] is List) {
      for (final x in (m['rosterNames'] as List)) {
        final s = x.toString().trim();
        if (s.isNotEmpty) rNames.add(s);
      }
    }
    final stMap = <String, String>{};
    if (m['statusByName'] is Map) {
      (m['statusByName'] as Map).forEach((k, v) {
        stMap[k.toString()] = v.toString().trim().toUpperCase();
      });
    }
    return _FaceAttendanceSession(
      className: (m['className'] ?? '').toString(),
      totalRoster:
          (m['totalRoster'] is num) ? (m['totalRoster'] as num).toInt() : 0,
      timestampMs: (m['timestampMs'] is num)
          ? (m['timestampMs'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch,
      recognized: rec,
      unknownFaces: unk,
      rosterNames: rNames,
      statusByName: stMap,
    );
  }
}

class StudentCountScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final void Function(String className, Map<String, String> statusByName)?
      onSyncAttendanceToDiemDanh;

  const StudentCountScreen({
    super.key,
    required this.data,
    this.onSyncAttendanceToDiemDanh,
  });

  @override
  State<StudentCountScreen> createState() => _StudentCountScreenState();
}

class _StudentCountScreenState extends State<StudentCountScreen> {
  static const String _historyKey = 'dnt_student_count_history_v1';
  static const String _lastClassKey = 'dnt_student_count_last_class_v1';
  static const String _faceSessionKey = 'dnt_face_attendance_session_v1';

  final TextEditingController _customClassCtrl = TextEditingController();
  final TextEditingController _rosterCtrl = TextEditingController();

  Map<String, int> _classRosters = {};
  List<String> _classNames = [];
  String _selectedClass = '';
  String _homeroomClass = '';
  String _cachedHomeroomClass = '';
  String _lastSavedClass = '';
  bool _userPickedClass = false;
  bool _isLaunching = false;
  List<_StudentCountRecord> _history = [];
  _FaceAttendanceSession? _faceSession;
  String _faceTableFilter = 'all'; // all, recognized, unseen

  @override
  void initState() {
    super.initState();
    _rebuildClassRosters();
    _loadState();
  }

  @override
  void didUpdateWidget(covariant StudentCountScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) {
      _rebuildClassRosters();
    }
  }

  @override
  void dispose() {
    _customClassCtrl.dispose();
    _rosterCtrl.dispose();
    super.dispose();
  }

  void _rebuildClassRosters() {
    final rosters = <String, int>{};

    // 1. From classStats
    widget.data.classStats.forEach((cls, stats) {
      final key = cls.trim();
      if (key.isEmpty) return;
      final total = stats['total'] ?? stats['siSo'] ?? stats['count'];
      if (total is num && total.toInt() > 0) {
        rosters[key] = total.toInt();
      }
    });

    // 2. From students list (count actual entries if classStats missing or 0)
    final countByClass = <String, int>{};
    for (final st in widget.data.students) {
      final cls = st.lop.trim();
      if (cls.isEmpty) continue;
      countByClass[cls] = (countByClass[cls] ?? 0) + 1;
      if (st.classTotal > 0 && !rosters.containsKey(cls)) {
        rosters[cls] = st.classTotal;
      }
    }
    countByClass.forEach((cls, cnt) {
      if ((rosters[cls] ?? 0) <= 0) {
        rosters[cls] = cnt;
      }
    });

    final names = rosters.keys.toList()..sort(_compareClassName);

    _classRosters = rosters;
    _classNames = names;

    final rawHr = widget.data.soKetLopName.trim().isNotEmpty
        ? widget.data.soKetLopName.trim()
        : _cachedHomeroomClass.trim();
    final matchedHr = _matchHomeroomClassName(rawHr, names);
    _homeroomClass = matchedHr.isNotEmpty ? matchedHr : rawHr;

    if (!_userPickedClass) {
      if (matchedHr.isNotEmpty) {
        _selectedClass = matchedHr;
        _rosterCtrl.text = '${rosters[matchedHr] ?? 0}';
      } else if (_lastSavedClass.isNotEmpty && rosters.containsKey(_lastSavedClass)) {
        _selectedClass = _lastSavedClass;
        _rosterCtrl.text = '${rosters[_lastSavedClass] ?? 0}';
      } else if (_selectedClass.isEmpty && names.isNotEmpty) {
        _selectedClass = names.first;
        _rosterCtrl.text = '${rosters[_selectedClass] ?? 0}';
      } else if (names.isEmpty && _homeroomClass.isNotEmpty && _customClassCtrl.text.trim().isEmpty) {
        _customClassCtrl.text = _homeroomClass;
      }
    } else if (_selectedClass.isNotEmpty && rosters.containsKey(_selectedClass)) {
      if (_rosterCtrl.text.trim().isEmpty) {
        _rosterCtrl.text = '${rosters[_selectedClass] ?? 0}';
      }
    }
  }

  String _normClassKey(String s) {
    return s
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'^l[ơớởỡợo]p\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+'), '');
  }

  String _matchHomeroomClassName(String candidate, List<String> names) {
    final cNorm = _normClassKey(candidate);
    if (cNorm.isEmpty) return '';
    for (final n in names) {
      if (_normClassKey(n) == cNorm) return n;
    }
    return '';
  }

  String _extractHomeroomFromSchoolClasses(dynamic rawClasses, String teacherName) {
    if (rawClasses is! List || teacherName.trim().isEmpty) return '';
    final tNorm = teacherName.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    for (final item in rawClasses) {
      if (item is! Map) continue;
      final gv = (item['tenGvcn'] ??
              item['ten_gvcn'] ??
              item['gvcn_name'] ??
              item['giao_vien_chu_nhiem'] ??
              item['gvcn'] ??
              '')
          .toString()
          .trim()
          .toLowerCase()
          .replaceAll(RegExp(r'\s+'), ' ');
      if (gv.isEmpty) continue;
      if (gv == tNorm || gv.contains(tNorm) || tNorm.contains(gv)) {
        final lop = (item['tenLop'] ?? item['ten_lop'] ?? item['name'] ?? '')
            .toString()
            .trim();
        if (lop.isNotEmpty) return lop;
      }
    }
    return '';
  }

  int _compareClassName(String a, String b) {
    final ra = RegExp(r'^(\d+)(.*)$').firstMatch(a.trim());
    final rb = RegExp(r'^(\d+)(.*)$').firstMatch(b.trim());
    if (ra != null && rb != null) {
      final na = int.tryParse(ra.group(1) ?? '') ?? 0;
      final nb = int.tryParse(rb.group(1) ?? '') ?? 0;
      if (na != nb) return na.compareTo(nb);
      return (ra.group(2) ?? '').compareTo(rb.group(2) ?? '');
    }
    return a.compareTo(b);
  }

  Future<void> _loadState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastCls = (prefs.getString(_lastClassKey) ?? '').trim();
      final rawHist = prefs.getString(_historyKey);
      final rawFaceSess = prefs.getString(_faceSessionKey);
      _FaceAttendanceSession? loadedFaceSess;
      if (rawFaceSess != null && rawFaceSess.isNotEmpty) {
        try {
          final dec = jsonDecode(rawFaceSess);
          if (dec is Map) {
            loadedFaceSess = _FaceAttendanceSession.fromJson(
              Map<String, dynamic>.from(dec),
            );
          }
        } catch (_) {}
      }
      final parsed = <_StudentCountRecord>[];
      if (rawHist != null && rawHist.isNotEmpty) {
        final decoded = jsonDecode(rawHist);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              parsed.add(_StudentCountRecord.fromJson(
                Map<String, dynamic>.from(item),
              ));
            }
          }
        }
      }
      String resolvedHr = widget.data.soKetLopName.trim();
      if (resolvedHr.isEmpty) {
        try {
          final drSettings = await DailyReminderService.instance.loadSettings();
          if (drSettings.homeroomClassOverride.trim().isNotEmpty) {
            resolvedHr = drSettings.homeroomClassOverride.trim();
          }
        } catch (_) {}
      }
      if (resolvedHr.isEmpty) {
        try {
          final st = await ExtensionStorageService()
              .getItems(['schoolClassesInfo', 'userInfo']);
          final tName = widget.data.teacherName.trim().isNotEmpty
              ? widget.data.teacherName.trim()
              : (st['userInfo'] is Map
                  ? ((st['userInfo'] as Map)['fullName'] ??
                          (st['userInfo'] as Map)['tenGv'] ??
                          '')
                      .toString()
                      .trim()
                  : '');
          resolvedHr = _extractHomeroomFromSchoolClasses(
            st['schoolClassesInfo'],
            tName,
          );
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _history = parsed;
        _faceSession = loadedFaceSess;
        _lastSavedClass = lastCls;
        if (resolvedHr.isNotEmpty) {
          _cachedHomeroomClass = resolvedHr;
        }
        final effectiveHr = widget.data.soKetLopName.trim().isNotEmpty
            ? widget.data.soKetLopName.trim()
            : _cachedHomeroomClass.trim();
        final matchedHr = _matchHomeroomClassName(effectiveHr, _classNames);
        _homeroomClass = matchedHr.isNotEmpty ? matchedHr : effectiveHr;

        if (!_userPickedClass) {
          if (matchedHr.isNotEmpty) {
            _selectedClass = matchedHr;
            _rosterCtrl.text = '${_classRosters[matchedHr] ?? 0}';
          } else if (lastCls.isNotEmpty && _classRosters.containsKey(lastCls)) {
            _selectedClass = lastCls;
            _rosterCtrl.text = '${_classRosters[lastCls] ?? 0}';
          } else if (_homeroomClass.isNotEmpty && _classNames.isEmpty) {
            _customClassCtrl.text = _homeroomClass;
          } else if (lastCls.isNotEmpty && _classNames.isEmpty) {
            _customClassCtrl.text = lastCls;
          }
        }
      });
    } catch (_) {}
  }

  Future<void> _saveHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = _history.take(40).map((e) => e.toJson()).toList();
      await prefs.setString(_historyKey, jsonEncode(trimmed));
    } catch (_) {}
  }

  String get _effectiveClassName {
    if (_classNames.isNotEmpty && _selectedClass.isNotEmpty) {
      return _selectedClass;
    }
    final custom = _customClassCtrl.text.trim();
    return custom.isEmpty ? 'Lớp chưa đặt tên' : custom;
  }

  int get _effectiveRoster {
    final parsed = int.tryParse(_rosterCtrl.text.trim());
    if (parsed != null && parsed >= 0) return parsed;
    return _classRosters[_selectedClass] ?? 0;
  }

  Future<void> _startCount(String startMode) async {
    if (_isLaunching) return;
    if (!Platform.isAndroid) {
      _showSnack('Tính năng đếm học sinh AI hiện chỉ hỗ trợ trên Android.');
      return;
    }

    final cls = _effectiveClassName;
    final roster = _effectiveRoster;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastClassKey, cls);
    } catch (_) {}

    setState(() => _isLaunching = true);
    try {
      final res = await BackgroundPermissionService.instance.openPersonCounter(
        className: cls,
        rosterCount: roster,
        startMode: startMode,
      );
      if (!mounted) return;
      if (res != null) {
        final rec = _StudentCountRecord(
          id: '${DateTime.now().millisecondsSinceEpoch}',
          className: (res['className'] ?? cls).toString().trim().isEmpty
              ? cls
              : (res['className'] ?? cls).toString().trim(),
          totalRoster: (res['totalRoster'] is num)
              ? (res['totalRoster'] as num).toInt()
              : roster,
          detectedCount: (res['detectedCount'] is num)
              ? (res['detectedCount'] as num).toInt()
              : 0,
          manualAdded: (res['manualAdded'] is num)
              ? (res['manualAdded'] as num).toInt()
              : 0,
          manualRemoved: (res['manualRemoved'] is num)
              ? (res['manualRemoved'] as num).toInt()
              : 0,
          finalCount: (res['finalCount'] is num)
              ? (res['finalCount'] as num).toInt()
              : 0,
          absentCount: (res['absentCount'] is num)
              ? (res['absentCount'] as num).toInt()
              : 0,
          timestampMs: (res['timestampMs'] is num)
              ? (res['timestampMs'] as num).toInt()
              : DateTime.now().millisecondsSinceEpoch,
        );
        setState(() {
          _history = [rec, ..._history].take(40).toList();
        });
        await _saveHistory();
        _showSnack('Đã lưu kết quả đếm lớp ${rec.className}: ${rec.finalCount} HS');
      }
    } finally {
      if (mounted) {
        setState(() => _isLaunching = false);
      }
    }
  }

  String _normStudentName(String s) {
    return s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  Future<void> _saveFaceSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_faceSession == null) {
        await prefs.remove(_faceSessionKey);
      } else {
        await prefs.setString(
          _faceSessionKey,
          jsonEncode(_faceSession!.toJson()),
        );
      }
    } catch (_) {}
  }

  Future<void> _startFaceAttendanceScan([String startMode = 'camera']) async {
    if (_isLaunching) return;
    if (!Platform.isAndroid) {
      _showSnack('Tính năng quét khuôn mặt điểm danh chỉ hỗ trợ trên Android.');
      return;
    }

    setState(() => _isLaunching = true);
    try {
      final cls = _effectiveClassName;
      final roster = _effectiveRoster;
      final stored = await FaceRecognitionService.instance.loadAll();
      if (!mounted) return;
      if (stored.isEmpty) {
        _showSnack(
          'Chưa có dữ liệu khuôn mặt. Hãy vào tab Tra cứu -> Nhận diện khuôn mặt để đồng bộ ảnh học sinh trước.',
        );
        return;
      }

      final clsNorm = _normClassKey(cls);
      final hasInClass = clsNorm.isNotEmpty &&
          stored.values.any((e) => _normClassKey(e.lop) == clsNorm);
      final storePath = await FaceRecognitionService.instance.getStoreFilePath();
      final activeModelCfgs =
          await FaceRecognitionService.instance.getActiveNativeModelConfigs();
      final ensembleMode =
          FaceRecognitionService.instance.modelsNotifier.value.ensembleMode;

      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_lastClassKey, cls);
      } catch (_) {}

      final res = await BackgroundPermissionService.instance.openLiveFaceScanner(
        studentsFilePath: storePath,
        classFilter: hasInClass ? cls : '',
        startMode: startMode,
        modelsJson: jsonEncode(activeModelCfgs),
        ensembleMode: ensembleMode,
        attendanceMode: true,
        attendanceClassName: cls,
        attendanceRosterCount: roster,
      );
      if (!mounted || res == null) return;
      final rawJson = (res['attendanceResultJson'] ?? '').toString().trim();
      if (rawJson.isEmpty) return;

      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return;
      final recList = <_FaceRecognizedItem>[];
      final recByNorm = <String, _FaceRecognizedItem>{};
      if (decoded['recognized'] is List) {
        for (final x in (decoded['recognized'] as List)) {
          if (x is Map) {
            final item =
                _FaceRecognizedItem.fromJson(Map<String, dynamic>.from(x));
            if (item.hoTen.isNotEmpty) {
              recList.add(item);
              recByNorm[_normStudentName(item.hoTen)] = item;
            }
          }
        }
      }
      final unkList = <_FaceUnknownItem>[];
      if (decoded['unknownFaces'] is List) {
        for (final x in (decoded['unknownFaces'] as List)) {
          if (x is Map) {
            final u = _FaceUnknownItem.fromJson(Map<String, dynamic>.from(x));
            if (u.imagePath.isNotEmpty) unkList.add(u);
          }
        }
      }

      // Danh sách sĩ số lớp từ dữ liệu vnEdu đã đồng bộ
      final rosterNames = <String>[];
      final seenNorm = <String>{};
      for (final st in widget.data.students) {
        if (clsNorm.isNotEmpty && _normClassKey(st.lop) != clsNorm) continue;
        final nm = st.hoTen.trim();
        final nk = _normStudentName(nm);
        if (nm.isNotEmpty && seenNorm.add(nk)) {
          rosterNames.add(nm);
        }
      }
      for (final r in recList) {
        final nk = _normStudentName(r.hoTen);
        if (seenNorm.add(nk)) {
          rosterNames.add(r.hoTen);
        }
      }

      // Trạng thái mặc định: đã nhận diện chắc chắn -> '' (Có mặt), chưa thấy -> 'K' (Không phép)
      final statusMap = <String, String>{};
      for (final name in rosterNames) {
        final nk = _normStudentName(name);
        statusMap[name] = recByNorm.containsKey(nk) ? '' : 'K';
      }

      final ts = (decoded['timestampMs'] is num)
          ? (decoded['timestampMs'] as num).toInt()
          : DateTime.now().millisecondsSinceEpoch;
      final effectiveTotal =
          roster > 0 ? roster : rosterNames.length;
      final presentCount = statusMap.values.where((v) => v.isEmpty).length;
      final absentCount =
          (effectiveTotal - presentCount).clamp(0, effectiveTotal);

      final session = _FaceAttendanceSession(
        className: cls,
        totalRoster: effectiveTotal,
        timestampMs: ts,
        recognized: recList,
        unknownFaces: unkList,
        rosterNames: rosterNames,
        statusByName: statusMap,
      );

      final recSummary = _StudentCountRecord(
        id: '$ts',
        className: cls,
        totalRoster: effectiveTotal,
        detectedCount: recList.length,
        manualAdded: 0,
        manualRemoved: 0,
        finalCount: presentCount,
        absentCount: absentCount,
        timestampMs: ts,
      );

      setState(() {
        _faceSession = session;
        _faceTableFilter = 'all';
        _history = [recSummary, ..._history].take(40).toList();
      });
      await _saveFaceSession();
      await _saveHistory();
      _showSnack(
        'Đã quét mặt lớp $cls: ${recList.length} chắc chắn, ${unkList.length} chưa rõ.',
      );
    } catch (e) {
      if (mounted) {
        _showSnack('Lỗi khi quét khuôn mặt điểm danh: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isLaunching = false);
      }
    }
  }

  void _updateFaceStudentStatus(String hoTen, String newCode) {
    final s = _faceSession;
    if (s == null) return;
    final nextMap = Map<String, String>.from(s.statusByName);
    nextMap[hoTen] = newCode;
    setState(() {
      _faceSession = _FaceAttendanceSession(
        className: s.className,
        totalRoster: s.totalRoster,
        timestampMs: s.timestampMs,
        recognized: s.recognized,
        unknownFaces: s.unknownFaces,
        rosterNames: s.rosterNames,
        statusByName: nextMap,
      );
    });
    _saveFaceSession();
  }

  Future<void> _assignUnknownFaceDialog(_FaceUnknownItem unk) async {
    final s = _faceSession;
    if (s == null) return;
    final recNorms =
        s.recognized.map((e) => _normStudentName(e.hoTen)).toSet();
    final unseen = s.rosterNames
        .where((name) => !recNorms.contains(_normStudentName(name)))
        .toList();
    if (unseen.isEmpty) {
      _showSnack('Tất cả học sinh trong danh sách lớp đều đã được nhận diện.');
      return;
    }

    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          maxChildSize: 0.85,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                child: Row(
                  children: [
                    if (File(unk.imagePath).existsSync())
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.file(
                          File(unk.imagePath),
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                        ),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Gán khuôn mặt vào học sinh',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            'Chọn trong ${unseen.length} em chưa quét thấy của lớp ${s.className}',
                            style: const TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  controller: scrollCtrl,
                  itemCount: unseen.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, idx) {
                    final name = unseen[idx];
                    return ListTile(
                      dense: true,
                      leading: CircleAvatar(
                        radius: 14,
                        child: Text('${idx + 1}', style: const TextStyle(fontSize: 12)),
                      ),
                      title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      trailing: const Icon(Icons.check_circle_outline_rounded, size: 19),
                      onTap: () => Navigator.pop(ctx, name),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );

    if (picked == null || !mounted) return;
    final cur = _faceSession;
    if (cur == null) return;
    final nextRec = List<_FaceRecognizedItem>.from(cur.recognized)
      ..add(_FaceRecognizedItem(
        hoTen: picked,
        lop: cur.className,
        score: 1.0,
        scannedAtMs: DateTime.now().millisecondsSinceEpoch,
        manualAssigned: true,
      ));
    final nextUnk =
        cur.unknownFaces.where((u) => u.id != unk.id).toList();
    final nextStatus = Map<String, String>.from(cur.statusByName);
    nextStatus[picked] = '';

    setState(() {
      _faceSession = _FaceAttendanceSession(
        className: cur.className,
        totalRoster: cur.totalRoster,
        timestampMs: cur.timestampMs,
        recognized: nextRec,
        unknownFaces: nextUnk,
        rosterNames: cur.rosterNames,
        statusByName: nextStatus,
      );
    });
    await _saveFaceSession();
    _showSnack('Đã gán khuôn mặt cho $picked (Có mặt)');
  }

  Future<void> _copyFaceAttendanceReport(_FaceAttendanceSession s) async {
    final present = <String>[];
    final absentP = <String>[];
    final absentK = <String>[];
    for (final name in s.rosterNames) {
      final code = s.statusByName[name] ?? '';
      if (code == 'P') {
        absentP.add(name);
      } else if (code == 'K') {
        absentK.add(name);
      } else {
        present.add(name);
      }
    }
    final buf = StringBuffer();
    buf.writeln('📋 ĐIỂM DANH QUÉT KHUÔN MẶT LỚP ${s.className.toUpperCase()}');
    buf.writeln('⏰ ${_formatTime(s.timestampMs)}');
    buf.writeln('✅ Có mặt: ${present.length}/${s.rosterNames.length}');
    if (absentP.isNotEmpty) {
      buf.writeln('📝 Nghỉ có phép (P - ${absentP.length}): ${absentP.join(', ')}');
    }
    if (absentK.isNotEmpty) {
      buf.writeln('⚠️ Nghỉ không phép (K - ${absentK.length}): ${absentK.join(', ')}');
    }
    if (absentP.isEmpty && absentK.isEmpty) {
      buf.writeln('🎉 Đủ sĩ số!');
    }
    if (s.unknownFaces.isNotEmpty) {
      buf.writeln('❓ Chưa nhận diện được trên camera: ${s.unknownFaces.length} khuôn mặt');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    _showSnack('Đã sao chép bảng điểm danh lớp ${s.className}');
  }

  String _formatTime(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)} • ${two(dt.day)}/${two(dt.month)}/${dt.year}';
  }

  String _buildReportText(_StudentCountRecord r) {
    final dt = DateTime.fromMillisecondsSinceEpoch(r.timestampMs);
    String two(int n) => n.toString().padLeft(2, '0');
    final timeStr = '${two(dt.hour)}:${two(dt.minute)} ngày ${two(dt.day)}/${two(dt.month)}/${dt.year}';
    final buf = StringBuffer();
    buf.writeln('📊 BÁO CÁO ĐẾM SỸ SỐ LỚP ${r.className.toUpperCase()}');
    buf.writeln('⏰ Thời gian: $timeStr');
    if (r.totalRoster > 0) {
      buf.writeln('👥 Có mặt: ${r.finalCount}/${r.totalRoster} học sinh');
      if (r.finalCount < r.totalRoster) {
        buf.writeln('⚠️ Vắng: ${r.totalRoster - r.finalCount} học sinh');
      } else if (r.finalCount == r.totalRoster) {
        buf.writeln('✅ Đủ sỹ số');
      } else {
        buf.writeln('ℹ️ Phát hiện nhiều hơn sỹ số ${r.finalCount - r.totalRoster} người');
      }
    } else {
      buf.writeln('👥 Số học sinh đếm được: ${r.finalCount}');
    }
    if (r.manualAdded > 0 || r.manualRemoved > 0) {
      buf.writeln('✏️ AI: ${r.detectedCount} (+${r.manualAdded} / -${r.manualRemoved} chỉnh tay)');
    }
    return buf.toString().trim();
  }

  Future<void> _copyReport(_StudentCountRecord r) async {
    await Clipboard.setData(ClipboardData(text: _buildReportText(r)));
    _showSnack('Đã sao chép báo cáo sỹ số lớp ${r.className} (dán vào Zalo)');
  }

  Future<void> _deleteRecord(String id) async {
    setState(() {
      _history = _history.where((e) => e.id != id).toList();
    });
    await _saveHistory();
  }

  Future<void> _clearAllHistory() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xoá toàn bộ lịch sử đếm?'),
        content: const Text('Các lần đếm sỹ số đã lưu trên máy sẽ bị xoá.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Huỷ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Xoá hết'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() => _history = []);
      await _saveHistory();
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final cardBg = theme.cardTheme.color ?? cs.surface;
    final borderColor = cs.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9);
    final mutedText = cs.onSurfaceVariant;
    final latest = _history.isNotEmpty ? _history.first : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        // Intro banner
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F2922) : const Color(0xFFECFDF5),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0xFF10B981).withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.groups_3_rounded,
                  color: Color(0xFF10B981),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Đếm học sinh nhanh bằng AI (Offline)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Chỉ phát hiện người — không cần đăng ký khuôn mặt. Hỗ trợ quét trực tiếp hoặc chụp/chọn ảnh toàn lớp (tự chia vùng quét lớp đông) và chạm màn hình để cộng/trừ nhanh.',
                      style: TextStyle(fontSize: 12.5, color: mutedText, height: 1.35),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Class & Roster Selection Card
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.class_rounded, size: 18, color: Color(0xFF0EA5E9)),
                  const SizedBox(width: 6),
                  const Text(
                    'Chọn lớp cần đếm',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  const Spacer(),
                  if (_classNames.isNotEmpty)
                    Text(
                      '${_classNames.length} lớp từ vnEdu',
                      style: TextStyle(fontSize: 11.5, color: mutedText),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (_classNames.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  value: _classNames.contains(_selectedClass)
                      ? _selectedClass
                      : _classNames.first,
                  decoration: InputDecoration(
                    labelText: 'Lớp',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  items: _classNames.map((cls) {
                    final total = _classRosters[cls] ?? 0;
                    final isHr = _homeroomClass.isNotEmpty &&
                        _normClassKey(cls) == _normClassKey(_homeroomClass);
                    final cnTag = isHr ? ' ★ CN' : '';
                    return DropdownMenuItem<String>(
                      value: cls,
                      child: Text(
                        total > 0
                            ? 'Lớp $cls$cnTag (Sỹ số: $total)'
                            : 'Lớp $cls$cnTag',
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() {
                      _userPickedClass = true;
                      _selectedClass = val;
                      _rosterCtrl.text = '${_classRosters[val] ?? 0}';
                    });
                  },
                ),
              ] else ...[
                TextField(
                  controller: _customClassCtrl,
                  decoration: InputDecoration(
                    labelText: 'Tên lớp (VD: 7A1)',
                    hintText: 'Nhập tên lớp hoặc đồng bộ vnEdu để tự điền',
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _rosterCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Sỹ số đối chiếu (tuỳ chọn)',
                        hintText: '0 = chỉ đếm',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  if (_classRosters.containsKey(_selectedClass)) ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _rosterCtrl.text = '${_classRosters[_selectedClass] ?? 0}';
                        });
                      },
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      child: const Text('Mặc định'),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isLaunching ? null : () => _startCount('camera'),
                      icon: const Icon(Icons.camera_alt_rounded, size: 19),
                      label: const Text('Đếm trực tiếp'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _isLaunching ? null : () => _startCount('gallery'),
                      icon: const Icon(Icons.photo_library_rounded, size: 19),
                      label: const Text('Đếm từ ảnh'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _isLaunching
                          ? null
                          : () => _startFaceAttendanceScan('camera'),
                      icon: const Icon(Icons.face_retouching_natural_rounded,
                          size: 19),
                      label: const Text('Quét mặt điểm danh'),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF4F46E5),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _isLaunching
                          ? null
                          : () => _startFaceAttendanceScan('gallery'),
                      icon: const Icon(Icons.add_photo_alternate_rounded,
                          size: 19),
                      label: const Text('Điểm danh từ ảnh'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(11),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Bảng kết quả quét khuôn mặt & đồng bộ sang Điểm danh lớp
        if (_faceSession != null) ...[
          const SizedBox(height: 14),
          _buildFaceAttendanceTableCard(
            _faceSession!,
            cardBg,
            borderColor,
            mutedText,
            isDark,
          ),
        ],

        // Latest result card
        if (latest != null) ...[
          const SizedBox(height: 14),
          _buildLatestCard(latest, cardBg, borderColor, mutedText),
        ],

        // History list
        const SizedBox(height: 16),
        Row(
          children: [
            const Icon(Icons.history_rounded, size: 18, color: Color(0xFF6366F1)),
            const SizedBox(width: 6),
            Text(
              'Lịch sử đếm gần đây (${_history.length})',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
            const Spacer(),
            if (_history.isNotEmpty)
              TextButton(
                onPressed: _clearAllHistory,
                child: const Text('Xoá hết', style: TextStyle(fontSize: 12.5)),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_history.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: borderColor),
            ),
            child: Center(
              child: Text(
                'Chưa có lần đếm nào.\nChọn lớp và nhấn "Đếm trực tiếp" hoặc "Đếm từ ảnh" để bắt đầu.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: mutedText, height: 1.4),
              ),
            ),
          )
        else
          ..._history.map((rec) => _buildHistoryTile(rec, cardBg, borderColor, mutedText)),
      ],
    );
  }

  Widget _buildLatestCard(
    _StudentCountRecord r,
    Color cardBg,
    Color borderColor,
    Color mutedText,
  ) {
    final hasRoster = r.totalRoster > 0;
    final diff = r.totalRoster - r.finalCount;
    final Color statusColor;
    final String statusLabel;
    if (!hasRoster) {
      statusColor = const Color(0xFF0EA5E9);
      statusLabel = 'Đếm nhanh';
    } else if (diff == 0) {
      statusColor = const Color(0xFF10B981);
      statusLabel = 'Đủ sỹ số';
    } else if (diff > 0) {
      statusColor = const Color(0xFFF59E0B);
      statusLabel = 'Vắng $diff HS';
    } else {
      statusColor = const Color(0xFF8B5CF6);
      statusLabel = 'Dư ${-diff} người';
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: statusColor.withValues(alpha: 0.45), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Kết quả mới nhất • Lớp ${r.className}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${r.finalCount}',
                style: TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: statusColor,
                  height: 1.0,
                ),
              ),
              if (hasRoster) ...[
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    '/ ${r.totalRoster} học sinh',
                    style: TextStyle(fontSize: 15, color: mutedText, fontWeight: FontWeight.w600),
                  ),
                ),
              ] else ...[
                const SizedBox(width: 6),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    'học sinh',
                    style: TextStyle(fontSize: 15, color: mutedText, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
              const Spacer(),
              FilledButton.tonalIcon(
                onPressed: () => _copyReport(r),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Zalo'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_formatTime(r.timestampMs)}  •  AI phát hiện: ${r.detectedCount}'
            '${(r.manualAdded > 0 || r.manualRemoved > 0) ? ' (+${r.manualAdded}/-${r.manualRemoved} chỉnh tay)' : ''}',
            style: TextStyle(fontSize: 12, color: mutedText),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryTile(
    _StudentCountRecord r,
    Color cardBg,
    Color borderColor,
    Color mutedText,
  ) {
    final hasRoster = r.totalRoster > 0;
    final diff = r.totalRoster - r.finalCount;
    final String summary;
    if (!hasRoster) {
      summary = '${r.finalCount} HS';
    } else if (diff == 0) {
      summary = '${r.finalCount}/${r.totalRoster} • Đủ';
    } else if (diff > 0) {
      summary = '${r.finalCount}/${r.totalRoster} • Vắng $diff';
    } else {
      summary = '${r.finalCount}/${r.totalRoster} • Dư ${-diff}';
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF059669).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            alignment: Alignment.center,
            child: Text(
              r.className.length > 5 ? r.className.substring(0, 5) : r.className,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                color: Color(0xFF059669),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Lớp ${r.className}  •  $summary',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatTime(r.timestampMs),
                  style: TextStyle(fontSize: 11.5, color: mutedText),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy báo cáo Zalo',
            icon: const Icon(Icons.copy_rounded, size: 18),
            onPressed: () => _copyReport(r),
          ),
          IconButton(
            tooltip: 'Xoá',
            icon: Icon(Icons.delete_outline_rounded, size: 18, color: mutedText),
            onPressed: () => _deleteRecord(r.id),
          ),
        ],
      ),
    );
  }

  Widget _buildFaceAttendanceTableCard(
    _FaceAttendanceSession s,
    Color cardBg,
    Color borderColor,
    Color mutedText,
    bool isDark,
  ) {
    final recByNorm = <String, _FaceRecognizedItem>{};
    for (final r in s.recognized) {
      recByNorm[_normStudentName(r.hoTen)] = r;
    }

    int presentCount = 0;
    int absentCount = 0;
    for (final name in s.rosterNames) {
      final c = s.statusByName[name] ?? '';
      if (c == 'P' || c == 'K') {
        absentCount++;
      } else {
        presentCount++;
      }
    }

    final filteredNames = s.rosterNames.where((name) {
      final isRec = recByNorm.containsKey(_normStudentName(name));
      if (_faceTableFilter == 'recognized') return isRec;
      if (_faceTableFilter == 'unseen') return !isRec;
      return true;
    }).toList();

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFF4F46E5).withValues(alpha: 0.45),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.fact_check_rounded,
                size: 19,
                color: Color(0xFF4F46E5),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Bảng điểm danh khuôn mặt • Lớp ${s.className}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Xoá bảng này',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.close_rounded, size: 18, color: mutedText),
                onPressed: () {
                  setState(() => _faceSession = null);
                  _saveFaceSession();
                },
              ),
            ],
          ),
          Text(
            _formatTime(s.timestampMs),
            style: TextStyle(fontSize: 11.5, color: mutedText),
          ),
          const SizedBox(height: 10),

          // Summary chips
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _statPill(
                '✓ Chắc chắn: ${s.recognized.length}',
                const Color(0xFF10B981),
              ),
              _statPill(
                '❓ Chưa nhận diện: ${s.unknownFaces.length}',
                const Color(0xFFF59E0B),
              ),
              _statPill(
                'Có mặt: $presentCount • Vắng: $absentCount',
                const Color(0xFF6366F1),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Sync to DiemDanh button + Copy
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: widget.onSyncAttendanceToDiemDanh == null
                      ? null
                      : () {
                          widget.onSyncAttendanceToDiemDanh!(
                            s.className,
                            Map<String, String>.from(s.statusByName),
                          );
                        },
                  icon: const Icon(Icons.sync_alt_rounded, size: 18),
                  label: const Text('Đồng bộ sang Điểm danh lớp'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => _copyFaceAttendanceReport(s),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy'),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),

          // Unknown faces captured on camera
          if (s.unknownFaces.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark
                    ? const Color(0xFF2B2111)
                    : const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Khuôn mặt chưa nhận diện được (${s.unknownFaces.length}) — chạm để gán tên:',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFFD97706),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: s.unknownFaces.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final unk = s.unknownFaces[idx];
                        final exists = File(unk.imagePath).existsSync();
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _assignUnknownFaceDialog(unk),
                          child: Column(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: const Color(0xFFF59E0B),
                                    width: 1.5,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: exists
                                    ? Image.file(
                                        File(unk.imagePath),
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => const Icon(
                                          Icons.person_search_rounded,
                                          color: Color(0xFFF59E0B),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.person_search_rounded,
                                        color: Color(0xFFF59E0B),
                                      ),
                              ),
                              const SizedBox(height: 3),
                              const Text(
                                'Gán tên',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Filter tabs
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: Text('Tất cả (${s.rosterNames.length})'),
                selected: _faceTableFilter == 'all',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _faceTableFilter = 'all'),
              ),
              ChoiceChip(
                label: Text('Đã nhận diện (${s.recognized.length})'),
                selected: _faceTableFilter == 'recognized',
                visualDensity: VisualDensity.compact,
                onSelected: (_) =>
                    setState(() => _faceTableFilter = 'recognized'),
              ),
              ChoiceChip(
                label: Text(
                  'Chưa thấy (${(s.rosterNames.length - s.recognized.length).clamp(0, s.rosterNames.length)})',
                ),
                selected: _faceTableFilter == 'unseen',
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() => _faceTableFilter = 'unseen'),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Table header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1E293B)
                  : const Color(0xFFF1F5F9),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
            ),
            child: const Row(
              children: [
                SizedBox(
                  width: 26,
                  child: Text(
                    '#',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: Text(
                    'Học sinh',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                Text(
                  'Điểm danh',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),

          // Table rows
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: borderColor),
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(9)),
            ),
            child: filteredNames.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Center(
                      child: Text(
                        'Không có học sinh nào trong mục lọc này.',
                        style: TextStyle(fontSize: 12.5, color: mutedText),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (int i = 0; i < filteredNames.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: borderColor),
                        _buildFaceAttendanceRow(
                          index: i + 1,
                          name: filteredNames[i],
                          rec: recByNorm[_normStudentName(filteredNames[i])],
                          code: s.statusByName[filteredNames[i]] ?? '',
                          mutedText: mutedText,
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _statPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildFaceAttendanceRow({
    required int index,
    required String name,
    required _FaceRecognizedItem? rec,
    required String code,
    required Color mutedText,
  }) {
    final isRec = rec != null;
    final pct = isRec ? (rec.score * 100).round().clamp(50, 99) : 0;

    Widget statusBtn(String label, String val, Color activeColor) {
      final selected = code == val;
      return InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: () => _updateFaceStudentStatus(name, val),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? activeColor
                : activeColor.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected
                  ? activeColor
                  : activeColor.withValues(alpha: 0.3),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : activeColor,
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 26,
            child: Text(
              '$index',
              style: TextStyle(fontSize: 11.5, color: mutedText),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  isRec
                      ? (rec.manualAssigned
                          ? '✓ Đã gán tay'
                          : '📌 Chắc chắn • $pct%')
                      : 'Chưa quét thấy',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isRec
                        ? const Color(0xFF10B981)
                        : const Color(0xFFD97706),
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              statusBtn('✓', '', const Color(0xFF10B981)),
              const SizedBox(width: 4),
              statusBtn('P', 'P', const Color(0xFF0EA5E9)),
              const SizedBox(width: 4),
              statusBtn('K', 'K', const Color(0xFFEF4444)),
            ],
          ),
        ],
      ),
    );
  }
}
