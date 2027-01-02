import 'dart:async';
import 'package:flutter/material.dart';
import '../services/lesson_alarm_service.dart';
import '../services/offline_cache_service.dart';
import '../utils/ppct_lookup_controller.dart';

class TimetableScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final LessonBellSettings bellSettings;
  final bool isSyncing;
  final int? initialWeekNum;
  final int? initialThuNum;
  final int resetToCurrentTick;
  final Future<void> Function() onSyncOfflineData;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)
      onSignSingleLesson;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)?
      onGetSingleLessonDetail;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)?
      onDeleteSingleLesson;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)?
      onLookupPpct;
  final Future<void> Function(String lop, String tuan) onOpenSdbClassPage;
  final VoidCallback onOpenVnEduWeb;

  const TimetableScreen({
    super.key,
    required this.data,
    required this.bellSettings,
    required this.isSyncing,
    this.initialWeekNum,
    this.initialThuNum,
    this.resetToCurrentTick = 0,
    required this.onSyncOfflineData,
    required this.onSignSingleLesson,
    this.onGetSingleLessonDetail,
    this.onDeleteSingleLesson,
    this.onLookupPpct,
    required this.onOpenSdbClassPage,
    required this.onOpenVnEduWeb,
  });

  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

enum _LessonTimeState { past, current, next, upcoming }

class _TimetableScreenState extends State<TimetableScreen> {
  String _selectedWeek = '';
  late int _selectedThu; // 2..7
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    final wd = DateTime.now().weekday; // 1=Mon..7=Sun
    _selectedThu = widget.initialThuNum ?? ((wd >= 1 && wd <= 6) ? wd + 1 : 2);
    _syncDefaultWeek();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  String _formatMinutesDelta(int mins) {
    if (mins <= 1) return '1p';
    if (mins < 60) return '${mins}p';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}g' : '${h}g ${m}p';
  }

  Map<String, ({_LessonTimeState state, String label})> _computeTimeStates(
      List<LessonEntry> lessons) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final nowMin = now.hour * 60 + now.minute;

    // Sắp xếp theo thời gian bắt đầu để xác định đúng tiết kế tiếp gần nhất
    final entries = lessons.map((l) {
      final tNum = int.tryParse(l.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 1;
      final tr = widget.bellSettings.computePeriodTime(l.buoi, tNum);
      final d = _parseLessonDate(l.ngayFull);
      return (lesson: l, tr: tr, date: d);
    }).toList()
      ..sort((a, b) => a.tr.startMinutes.compareTo(b.tr.startMinutes));

    final out = <String, ({_LessonTimeState state, String label})>{};
    bool foundNext = false;

    for (final item in entries) {
      final l = item.lesson;
      final tr = item.tr;
      final d = item.date;

      if (d != null) {
        final ld = DateTime(d.year, d.month, d.day);
        if (ld.isBefore(today)) {
          out[l.uniqueKey] = (state: _LessonTimeState.past, label: 'Đã dạy');
          continue;
        }
        if (ld.isAfter(today)) {
          out[l.uniqueKey] =
              (state: _LessonTimeState.upcoming, label: 'Sắp tới');
          continue;
        }
      } else {
        // Fallback nếu thiếu ngày: chỉ coi là hôm nay khi đang xem đúng thứ hôm nay
        if (now.weekday + 1 != _selectedThu) {
          final isBeforeToday = _selectedThu < (now.weekday + 1);
          out[l.uniqueKey] = isBeforeToday
              ? (state: _LessonTimeState.past, label: 'Đã dạy')
              : (state: _LessonTimeState.upcoming, label: 'Sắp tới');
          continue;
        }
      }

      // Đúng ngày hôm nay
      if (nowMin >= tr.endMinutes) {
        out[l.uniqueKey] = (state: _LessonTimeState.past, label: 'Đã dạy');
      } else if (nowMin >= tr.startMinutes && nowMin < tr.endMinutes) {
        final rem = tr.endMinutes - nowMin;
        out[l.uniqueKey] = (
          state: _LessonTimeState.current,
          label: 'Đang dạy • còn ${_formatMinutesDelta(rem)}',
        );
      } else if (!foundNext) {
        foundNext = true;
        final wait = tr.startMinutes - nowMin;
        final label = wait <= 180
            ? 'Sắp tới • ${_formatMinutesDelta(wait)} nữa'
            : 'Sắp tới';
        out[l.uniqueKey] = (state: _LessonTimeState.next, label: label);
      } else {
        out[l.uniqueKey] = (state: _LessonTimeState.upcoming, label: 'Sắp tới');
      }
    }
    return out;
  }

  @override
  void didUpdateWidget(covariant TimetableScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetToCurrentTick != oldWidget.resetToCurrentTick) {
      final wd = DateTime.now().weekday;
      _selectedThu = (wd >= 1 && wd <= 6) ? wd + 1 : 2;
      _syncDefaultWeek();
      return;
    }
    if (widget.initialThuNum != null &&
        widget.initialThuNum != oldWidget.initialThuNum) {
      _selectedThu = widget.initialThuNum!;
    }
    if (widget.initialWeekNum != null &&
        widget.initialWeekNum != oldWidget.initialWeekNum) {
      final match = _availableWeeks.where(
        (k) =>
            k.replaceAll(RegExp(r'\D'), '') == widget.initialWeekNum.toString(),
      );
      if (match.isNotEmpty) _selectedWeek = match.first;
    }
    if (_selectedWeek.isEmpty ||
        !_availableWeeks.contains(_selectedWeek) ||
        oldWidget.data.lessons.length != widget.data.lessons.length) {
      _syncDefaultWeek();
    }
  }

  int? _extractSmallWeekNum(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final mLabel = RegExp(r'(?:tuần|tuan|week|t|w)\s*(\d{1,2})\b', caseSensitive: false).firstMatch(s);
    if (mLabel != null) {
      final n = int.tryParse(mLabel.group(1) ?? '');
      if (n != null && n >= 1 && n <= 45) return n;
    }
    if (RegExp(r'^\d{1,2}$').hasMatch(s)) {
      final n = int.tryParse(s);
      if (n != null && n >= 1 && n <= 45) return n;
    }
    return null;
  }

  DateTime? _parseWeekKeyDate(String raw) {
    final s = raw.trim();
    final mIso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(s);
    if (mIso != null) {
      final y = int.tryParse(mIso.group(1)!) ?? 0;
      final mo = int.tryParse(mIso.group(2)!) ?? 0;
      final d = int.tryParse(mIso.group(3)!) ?? 0;
      if (y >= 2020 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, mo, d);
      }
    }
    final digits = s.replaceAll(RegExp(r'\D'), '');
    if (digits.length == 8) {
      final y = int.tryParse(digits.substring(0, 4)) ?? 0;
      final mo = int.tryParse(digits.substring(4, 6)) ?? 0;
      final d = int.tryParse(digits.substring(6, 8)) ?? 0;
      if (y >= 2020 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, mo, d);
      }
    }
    return null;
  }

  DateTime? _parseAnyLessonDate(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final mDmy = RegExp(r'(\d{1,2})/(\d{1,2})/(\d{4})').firstMatch(s);
    if (mDmy != null) {
      final d = int.tryParse(mDmy.group(1)!) ?? 0;
      final mo = int.tryParse(mDmy.group(2)!) ?? 0;
      final y = int.tryParse(mDmy.group(3)!) ?? 0;
      if (y >= 2020 && mo >= 1 && mo <= 12 && d >= 1 && d <= 31) {
        return DateTime(y, mo, d);
      }
    }
    return _parseWeekKeyDate(s);
  }

  int? _resolveWeekNumber(String weekKey) {
    final direct = _extractSmallWeekNum(weekKey);
    if (direct != null) return direct;
    DateTime? targetDate = _parseWeekKeyDate(weekKey);
    for (final l in widget.data.lessons) {
      if (l.weekKey != weekKey) continue;
      final fromLabel = _extractSmallWeekNum(l.weekLabel);
      if (fromLabel != null) return fromLabel;
      targetDate ??= _parseAnyLessonDate(l.ngayFull);
    }
    if (targetDate != null) {
      final targetMon = targetDate.subtract(Duration(days: targetDate.weekday - 1));
      for (final l in widget.data.lessons) {
        final refNum = _extractSmallWeekNum(l.weekKey) ?? _extractSmallWeekNum(l.weekLabel);
        if (refNum == null) continue;
        final refDate = _parseAnyLessonDate(l.ngayFull);
        if (refDate == null) continue;
        final refMon = refDate.subtract(Duration(days: refDate.weekday - 1));
        final diffWeeks = (targetMon.difference(refMon).inDays / 7.0).round();
        final inferred = refNum + diffWeeks;
        if (inferred >= 1 && inferred <= 45) return inferred;
      }
    }
    return null;
  }

  String _formatWeekTitle(String weekKey) {
    final num = _resolveWeekNumber(weekKey);
    if (num != null) return 'Tuần $num';
    final dt = _parseWeekKeyDate(weekKey);
    if (dt != null) {
      final dd = dt.day.toString().padLeft(2, '0');
      final mm = dt.month.toString().padLeft(2, '0');
      return 'Tuần $dd/$mm';
    }
    return weekKey.startsWith('Tuần') ? weekKey : 'Tuần $weekKey';
  }

  List<String> get _availableWeeks {
    final set = <String>{};
    for (final l in widget.data.lessons) {
      if (l.weekKey.isNotEmpty) set.add(l.weekKey);
    }
    final list = set.toList()
      ..sort((a, b) {
        final na = _resolveWeekNumber(a);
        final nb = _resolveWeekNumber(b);
        if (na != null && nb != null) return na.compareTo(nb);
        final da = _parseWeekKeyDate(a);
        final db = _parseWeekKeyDate(b);
        if (da != null && db != null) return da.compareTo(db);
        return a.compareTo(b);
      });
    return list;
  }

  void _syncDefaultWeek() {
    final weeks = _availableWeeks;
    if (weeks.isEmpty) {
      _selectedWeek = '';
      return;
    }
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Current calendar week: Monday 00:00 through Sunday 23:59:59
    final weekStart = today.subtract(Duration(days: now.weekday - 1));
    final weekEnd = weekStart.add(const Duration(days: 6));

    // 1. Exact match: any lesson falling in the current calendar week (Mon..Sun)
    String? closestWeek;
    int closestDistDays = 999999;

    for (final l in widget.data.lessons) {
      if (l.weekKey.isEmpty) continue;
      final d = _parseLessonDate(l.ngayFull);
      if (d == null) continue;
      if (!d.isBefore(weekStart) && !d.isAfter(weekEnd)) {
        _selectedWeek = l.weekKey;
        return;
      }
      final dist = d.difference(today).inDays.abs();
      if (dist < closestDistDays) {
        closestDistDays = dist;
        closestWeek = l.weekKey;
      }
    }

    // 2. Fallback: week closest to today's date (e.g. during holidays/breaks)
    if (closestWeek != null && weeks.contains(closestWeek)) {
      _selectedWeek = closestWeek;
      return;
    }
    _selectedWeek = weeks.last;
  }

  String _normBuoiKey(String raw) {
    final s = OfflineCacheService.normalizeVn(raw);
    if (s == '2' || s.contains('chieu') || s == 'c') return '2';
    if (s == '1' || s.contains('sang') || s == 's') return '1';
    return '';
  }

  Set<int> _parseTietNums(String raw) {
    final s = raw.trim();
    if (s.isEmpty) return const <int>{};
    final out = <int>{};
    final rangeMatch = RegExp(r'(\d+)\s*[-–]\s*(\d+)').firstMatch(s);
    if (rangeMatch != null) {
      final start = int.tryParse(rangeMatch.group(1)!) ?? 0;
      final end = int.tryParse(rangeMatch.group(2)!) ?? 0;
      if (start > 0 && end >= start && end - start <= 7) {
        for (int i = start; i <= end; i++) {
          out.add(i);
        }
        return out;
      }
    }
    for (final m in RegExp(r'\d+').allMatches(s)) {
      final v = int.tryParse(m.group(0)!);
      if (v != null && v > 0 && v <= 10) out.add(v);
    }
    return out;
  }

  bool _isUnsignedLesson(LessonEntry l) {
    final wNum = int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? -1;
    final lLop = l.lop.trim().toUpperCase();
    final lMon = OfflineCacheService.normalizeVn(l.mon);
    final lBuoi = _normBuoiKey(l.buoi);
    final lTiets = _parseTietNums(l.tietTkb);
    for (final a in widget.data.unsignedAlerts) {
      if (wNum > 0 && a.tuan != wNum) continue;
      if (a.thuNum > 0 && l.thuNum > 0 && a.thuNum != l.thuNum) continue;
      final aLops = a.lop
          .split(RegExp(r'[,;]'))
          .map((e) => e.trim().toUpperCase())
          .where((e) => e.isNotEmpty)
          .toList();
      if (aLops.isNotEmpty && !aLops.contains(lLop)) continue;
      final aMon = OfflineCacheService.normalizeVn(a.mon);
      if (!(lMon == aMon || lMon.contains(aMon) || aMon.contains(lMon))) continue;
      final aBuoi = _normBuoiKey(a.buoi.isNotEmpty ? a.buoi : a.thuBuoi);
      if (aBuoi.isNotEmpty && lBuoi.isNotEmpty && aBuoi != lBuoi) continue;
      final aTiets = _parseTietNums(a.tiet);
      if (aTiets.isNotEmpty && lTiets.isNotEmpty && aTiets.intersection(lTiets).isEmpty) {
        continue;
      }
      return true;
    }
    return false;
  }

  DateTime? _parseLessonDate(String dStr) {
    final m = RegExp(r'^(\d{1,2})/(\d{1,2})/(\d{4})$').firstMatch(dStr.trim());
    if (m == null) return null;
    return DateTime(
      int.parse(m.group(3)!),
      int.parse(m.group(2)!),
      int.parse(m.group(1)!),
    );
  }

  bool _isConfirmedSigned(LessonEntry l) {
    if (widget.data.signedSlotKeys.isEmpty) return false;
    final wStr = l.weekKey.replaceAll(RegExp(r'\D'), '');
    final thuStr = l.thuNum > 0 ? '${l.thuNum}' : l.thu.replaceAll(RegExp(r'\D'), '');
    final buoiStr = _normBuoiKey(l.buoi);
    final lopStr = l.lop.trim().toUpperCase();
    final tiets = _parseTietNums(l.tietTkb);
    if (wStr.isEmpty || thuStr.isEmpty || lopStr.isEmpty || tiets.isEmpty) {
      return false;
    }
    for (final t in tiets) {
      if (buoiStr.isNotEmpty &&
          widget.data.signedSlotKeys.contains('$wStr|$thuStr|$buoiStr|$t|$lopStr')) {
        return true;
      }
      if (widget.data.signedSlotKeys.contains('$wStr|$thuStr|*|$t|$lopStr')) {
        return true;
      }
    }
    return false;
  }

  String _signStatusText(LessonEntry l) {
    if (_isConfirmedSigned(l)) return 'Đã ký SĐB';
    if (_isUnsignedLesson(l)) return 'Chưa ký SĐB';
    final d = _parseLessonDate(l.ngayFull);
    final now = DateTime.now();
    final todayEnd = DateTime(now.year, now.month, now.day, 23, 59, 59);
    if (d != null && d.isAfter(todayEnd)) {
      return 'Chưa đến tiết';
    }
    return 'Đã ký SĐB';
  }

  Future<void> _openSignSheet(LessonEntry lesson) async {
    final learnedRemarks =
        await OfflineCacheService.loadFrequentRemarks(minExclusiveCount: 5);
    if (!mounted) return;
    final learnedKeys = learnedRemarks
        .map((e) => e.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase())
        .toSet();
    String normVnForMatch(String input, bool ignoreAccents) {
      var s = input.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (!ignoreAccents) return s;
      const src =
          'àáạảãâầấậẩẫăằắặẳẵèéẹẻẽêềếệểễìíịỉĩòóọỏõôồốộổỗơờớợởỡùúụủũưừứựửữỳýỵỷỹđ';
      const dst =
          'aaaaaaaaaaaaaaaaaeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyyd';
      final sb = StringBuffer();
      for (var i = 0; i < s.length; i++) {
        final idx = src.indexOf(s[i]);
        sb.write(idx >= 0 ? dst[idx] : s[i]);
      }
      return sb.toString();
    }

    final normLessonTitle = normVnForMatch(
      lesson.tenBai,
      widget.data.testLessonIgnoreAccents,
    );
    final isTestLesson = normLessonTitle.isNotEmpty &&
        widget.data.testLessonKeywords.any((kw) {
          final nKw = normVnForMatch(kw, widget.data.testLessonIgnoreAccents);
          return nKw.isNotEmpty && normLessonTitle.contains(nKw);
        });
    final testPresets = widget.data.testReviewPresets
        .where((p) => p.trim().isNotEmpty)
        .toList();
    final testKeys = testPresets
        .map((e) => e.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase())
        .toSet();
    final combinedPresets = <String>[
      if (isTestLesson) ...testPresets,
      ...learnedRemarks.where((p) {
        final k = p.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
        return !isTestLesson || !testKeys.contains(k);
      }),
      ...widget.data.reviewPresets.where((p) {
        final k = p.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
        return k.isNotEmpty &&
            !learnedKeys.contains(k) &&
            (!isTestLesson || !testKeys.contains(k));
      }),
    ];
    final nhanXetCtrl = TextEditingController(
      text: isTestLesson
          ? (testPresets.isNotEmpty ? testPresets.first : 'Lớp nghiêm túc')
          : (combinedPresets.isNotEmpty
              ? combinedPresets.first
              : 'Học sinh tích cực, hiểu bài.'),
    );
    final tenBaiCtrl = TextEditingController(text: lesson.tenBai);
    final ppctCtrl = TextEditingController(text: lesson.ppctRaw);
    final diemCtrl = TextEditingController();
    final ktmCtrl = TextEditingController();
    final nghiCtrl = TextEditingController(text: '0');
    String xepLoai = '1';
    bool submitting = false;
    bool deleting = false;
    final bool isSignedLesson = _signStatusText(lesson) == 'Đã ký SĐB';
    bool loadingDetail = isSignedLesson && widget.onGetSingleLessonDetail != null;
    bool detailFetchStarted = false;
    final ppctHelper = PpctLookupController()
      ..setManualTitle(tenBaiCtrl.text.trim().isNotEmpty);
    bool initialPpctChecked = false;
    String loadedChitietId = '';

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          if (loadingDetail && !detailFetchStarted) {
            detailFetchStarted = true;
            widget.onGetSingleLessonDetail!({
              'lop': lesson.lop,
              'mon': lesson.mon,
              'ppct': lesson.ppctRaw,
              'tuan': lesson.weekKey,
              'thuNum': lesson.thuNum,
              'tiet': lesson.tietTkb,
              'buoi': lesson.buoi,
            }).then((res) {
              if (!ctx.mounted) return;
              setSheetState(() {
                loadingDetail = false;
                if (res['ok'] == true && res['detail'] is Map) {
                  final d = Map<String, dynamic>.from(res['detail'] as Map);
                  loadedChitietId = (d['chitietId'] ?? '').toString();
                  final tb = (d['tenBai'] ?? '').toString().trim();
                  final pp = (d['ppct'] ?? '').toString().trim();
                  final nx = (d['nhanXet'] ?? '').toString().trim();
                  final xl = (d['xepLoaiId'] ?? '').toString().trim();
                  final dm = (d['diem'] ?? '').toString().trim();
                  final ktm = (d['kiemTraMieng'] ?? '').toString().trim();
                  final ng = (d['soLuongNghi'] ?? '').toString().trim();
                  if (tb.isNotEmpty) tenBaiCtrl.text = tb;
                  if (pp.isNotEmpty) ppctCtrl.text = pp;
                  if (nx.isNotEmpty) nhanXetCtrl.text = nx;
                  if (['1', '2', '3', '4'].contains(xl)) xepLoai = xl;
                  if (dm.isNotEmpty) diemCtrl.text = dm;
                  if (ktm.isNotEmpty) ktmCtrl.text = ktm;
                  if (ng.isNotEmpty) nghiCtrl.text = ng;
                }
              });
            });
          }
          final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFF64748B) : Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: Theme.of(ctx).colorScheme.primary,
                        foregroundColor: Colors.white,
                        child: Text(
                          lesson.lop.isNotEmpty
                              ? lesson.lop
                              : 'T${lesson.tietTkb}',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isSignedLesson
                                  ? 'Tiết đã ký SĐB • ${lesson.mon}'
                                  : 'Ký Sổ đầu bài • ${lesson.mon}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Lớp ${lesson.lop} • ${lesson.buoiLabel} Tiết ${lesson.tietTkb} • Thứ ${lesson.thuNum} (${lesson.ngayFull})',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (loadingDetail) ...[
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(minHeight: 2.5),
                    const SizedBox(height: 4),
                    Text(
                      'Đang tải thông tin tiết đã ký từ vnEdu...',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Theme.of(ctx).colorScheme.primary,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Builder(
                    builder: (_) {
                      Future<PpctLookupOutcome> fetchSdbPpct() async {
                        final res = await widget.onLookupPpct!({
                          'tuan': int.tryParse(lesson.weekKey.replaceAll(RegExp(r'\D'), '')) ?? 0,
                          'lop': lesson.lop,
                          'mon': lesson.mon,
                          'phanMon': lesson.phanMon,
                          'khoi': lesson.khoi,
                          'tiet': ppctCtrl.text.trim(),
                        });
                        return PpctLookupOutcome.fromBridge(res);
                      }

                      if (!initialPpctChecked &&
                          !isSignedLesson &&
                          widget.onLookupPpct != null &&
                          tenBaiCtrl.text.trim().isEmpty &&
                          ppctCtrl.text.trim().isNotEmpty) {
                        initialPpctChecked = true;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (ctx.mounted) {
                            ppctHelper.runNow(
                              fetcher: fetchSdbPpct,
                              onApplyTitle: (tb) => tenBaiCtrl.text = tb,
                              onStateChanged: () {
                                if (ctx.mounted) setSheetState(() {});
                              },
                            );
                          }
                        });
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: tenBaiCtrl,
                                  onChanged: (v) => ppctHelper.markManualTitle(v),
                                  decoration: InputDecoration(
                                    labelText: ppctHelper.isLoading
                                        ? 'Tên bài dạy (Đang tra PPCT...)'
                                        : 'Tên bài dạy',
                                    border: const OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 1,
                                child: TextField(
                                  controller: ppctCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'PPCT',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  onChanged: (_) {
                                    if (widget.onLookupPpct == null) return;
                                    if (ppctCtrl.text.trim().isEmpty) {
                                      ppctHelper.cancel();
                                      if (ctx.mounted) setSheetState(() {});
                                      return;
                                    }
                                    ppctHelper.schedule(
                                      delay: const Duration(milliseconds: 450),
                                      fetcher: fetchSdbPpct,
                                      onApplyTitle: (tb) => tenBaiCtrl.text = tb,
                                      onStateChanged: () {
                                        if (ctx.mounted) setSheetState(() {});
                                      },
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                          if (ppctHelper.statusMessage.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                ppctHelper.statusMessage,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: ppctHelper.isError
                                      ? Colors.redAccent
                                      : (ppctHelper.isLoading
                                          ? Colors.blueAccent
                                          : Colors.orange),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Mẫu nhận xét nhanh:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: combinedPresets
                        .take(8)
                        .map(
                          (preset) {
                            final isAutoLearned = learnedKeys.contains(
                              preset.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase(),
                            );
                            return ActionChip(
                              avatar: isAutoLearned
                                  ? Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 15,
                                      color: Theme.of(ctx).colorScheme.primary,
                                    )
                                  : null,
                              label: Text(
                                preset,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              onPressed: () {
                                nhanXetCtrl.text = preset;
                              },
                            );
                          },
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: nhanXetCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Nhận xét tiết học',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          value: xepLoai,
                          decoration: const InputDecoration(
                            labelText: 'Xếp loại',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: '1', child: Text('Tốt')),
                            DropdownMenuItem(value: '2', child: Text('Khá')),
                            DropdownMenuItem(
                                value: '3', child: Text('Trung bình')),
                            DropdownMenuItem(value: '4', child: Text('Yếu')),
                          ],
                          onChanged: (v) =>
                              setSheetState(() => xepLoai = v ?? '1'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: nghiCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Vắng',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: diemCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Điểm',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: ktmCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Kiểm tra miệng (nếu có)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: submitting
                              ? null
                              : () async {
                                  Navigator.pop(ctx);
                                  await widget.onOpenSdbClassPage(
                                    lesson.lop,
                                    lesson.weekKey,
                                  );
                                },
                          icon: const Icon(Icons.open_in_browser_rounded),
                          label: const Text('Mở SĐB lớp'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          onPressed: submitting
                              ? null
                              : () async {
                                  setSheetState(() => submitting = true);
                                  final res = await widget.onSignSingleLesson({
                                    'lop': lesson.lop,
                                    'mon': lesson.mon,
                                    'phanMon': lesson.phanMon,
                                    'tuan': lesson.weekKey,
                                    'thuNum': lesson.thuNum,
                                    'tiet': lesson.tietTkb,
                                    'buoi': lesson.buoi,
                                    'ngay': lesson.ngayFull,
                                    'ppct': ppctCtrl.text.trim(),
                                    'tenBai': tenBaiCtrl.text.trim(),
                                    'nhanXet': nhanXetCtrl.text.trim(),
                                    'xepLoai': xepLoai,
                                    'diem': diemCtrl.text.trim(),
                                    'kiemTraMieng': ktmCtrl.text.trim(),
                                    'soLuongNghi': nghiCtrl.text.trim(),
                                    'chitietId': loadedChitietId,
                                  });
                                  setSheetState(() => submitting = false);
                                  if (!ctx.mounted) return;
                                  if (res['ok'] == true) {
                                    await OfflineCacheService.recordRemarkUsage(
                                      nhanXetCtrl.text.trim(),
                                    );
                                    if (!ctx.mounted) return;
                                    Navigator.pop(ctx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          (res['message'] ??
                                                  'Đã ký SĐB thành công!')
                                              .toString(),
                                        ),
                                      ),
                                    );
                                  } else {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          (res['error'] ??
                                                  'Không thể ký trực tiếp, hãy bấm Mở SĐB lớp')
                                              .toString(),
                                        ),
                                      ),
                                    );
                                  }
                                },
                          icon: submitting
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.edit_note_rounded),
                          label: Text(
                            submitting
                                ? (isSignedLesson ? 'Đang lưu...' : 'Đang ký...')
                                : (isSignedLesson ? 'Cập nhật SĐB' : 'Ký SĐB tiết này'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (isSignedLesson && widget.onDeleteSingleLesson != null) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Theme.of(ctx).colorScheme.error,
                          side: BorderSide(
                            color: Theme.of(ctx).colorScheme.error.withValues(alpha: 0.6),
                          ),
                        ),
                        onPressed: (submitting || deleting)
                            ? null
                            : () async {
                                final confirm = await showDialog<bool>(
                                  context: ctx,
                                  builder: (dCtx) => AlertDialog(
                                    title: const Text('Xóa tiết đã ký SĐB?'),
                                    content: Text(
                                      'Xác nhận xóa tiết ${lesson.tietTkb} (${lesson.mon}, lớp ${lesson.lop}) khỏi Sổ đầu bài?',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(dCtx, false),
                                        child: const Text('Hủy'),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: Theme.of(dCtx).colorScheme.error,
                                        ),
                                        onPressed: () => Navigator.pop(dCtx, true),
                                        child: const Text('Xóa tiết này'),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirm != true || !ctx.mounted) return;
                                setSheetState(() => deleting = true);
                                final res = await widget.onDeleteSingleLesson!({
                                  'lop': lesson.lop,
                                  'mon': lesson.mon,
                                  'ppct': ppctCtrl.text.trim().isNotEmpty ? ppctCtrl.text.trim() : lesson.ppctRaw,
                                  'tuan': lesson.weekKey,
                                  'thuNum': lesson.thuNum,
                                  'tiet': lesson.tietTkb,
                                  'buoi': lesson.buoi,
                                  'chitietId': loadedChitietId,
                                });
                                if (!ctx.mounted) return;
                                setSheetState(() => deleting = false);
                                if (res['ok'] == true) {
                                  Navigator.pop(ctx);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        (res['message'] ?? 'Đã xóa tiết SĐB!').toString(),
                                      ),
                                    ),
                                  );
                                } else {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        (res['error'] ?? 'Không thể xóa tiết này').toString(),
                                      ),
                                    ),
                                  );
                                }
                              },
                        icon: deleting
                            ? SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Theme.of(ctx).colorScheme.error,
                                ),
                              )
                            : const Icon(Icons.delete_outline_rounded),
                        label: Text(deleting ? 'Đang xóa...' : 'Xóa tiết đã ký'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    ppctHelper.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final weeks = _availableWeeks;
    final dayLessons = widget.data.lessons.where((l) {
      if (_selectedWeek.isNotEmpty && l.weekKey != _selectedWeek) return false;
      return l.thuNum == _selectedThu;
    }).toList()
      ..sort((a, b) {
        final bCmp = a.buoi.compareTo(b.buoi);
        if (bCmp != 0) return bCmp;
        final ta = int.tryParse(a.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final tb = int.tryParse(b.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 0;
        return ta.compareTo(tb);
      });

    final morning = dayLessons.where((l) => l.buoi != '2').toList();
    final afternoon = dayLessons.where((l) => l.buoi == '2').toList();
    final alarmKeys =
        LessonAlarmService.getAlarmLessonKeys(dayLessons, widget.bellSettings);

    return RefreshIndicator(
      onRefresh: widget.onSyncOfflineData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          // Top compact sync bar + Week picker
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.data.teacherName.isNotEmpty
                          ? widget.data.teacherName
                          : 'Thời khóa biểu cá nhân',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      widget.data.lastSyncedAt.isNotEmpty
                          ? 'Cập nhật theo LBG • Đã lưu ${widget.data.lastSyncedAt}'
                          : 'Cập nhật theo Lịch báo giảng (LBG) • Bấm Đồng bộ để tải',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (weeks.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: isDark ? const Color(0xFF475569) : Colors.grey.shade300,
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: weeks.contains(_selectedWeek)
                          ? _selectedWeek
                          : weeks.last,
                      isDense: true,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                      items: weeks
                          .map(
                            (w) => DropdownMenuItem(
                              value: w,
                              child: Text(_formatWeekTitle(w)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedWeek = v);
                      },
                    ),
                  ),
                ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: 'Đồng bộ nhanh TKB',
                style: IconButton.styleFrom(
                  backgroundColor: isDark
                      ? const Color(0xFF059669).withValues(alpha: 0.25)
                      : const Color(0xFFD1FAE5),
                  foregroundColor:
                      isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                ),
                onPressed: widget.isSyncing ? null : widget.onSyncOfflineData,
                icon: widget.isSyncing
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                        ),
                      )
                    : const Icon(Icons.bolt_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Day of week selector (current day first/selected by default)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ...[2, 3, 4, 5, 6, 7].map((thu) {
                final isSelected = _selectedThu == thu;
                final isToday = DateTime.now().weekday + 1 == thu;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: isSelected,
                    showCheckmark: false,
                    backgroundColor:
                        isDark ? const Color(0xFF1E293B) : Colors.white,
                    selectedColor:
                        isDark ? const Color(0xFF0EA5E9) : const Color(0xFF0068B7),
                    side: BorderSide(
                      color: isSelected
                          ? (isDark
                              ? const Color(0xFF0EA5E9)
                              : const Color(0xFF0068B7))
                          : (isDark
                              ? const Color(0xFF475569)
                              : const Color(0xFFCBD5E1)),
                    ),
                    label: Text(
                      isToday ? 'Thứ $thu (Nay)' : 'Thứ $thu',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w600,
                        color: isSelected
                            ? Colors.white
                            : (isDark
                                ? const Color(0xFFE2E8F0)
                                : const Color(0xFF1E293B)),
                      ),
                    ),
                    onSelected: (_) => setState(() => _selectedThu = thu),
                  ),
                );
              }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (dayLessons.isNotEmpty) ...[
            Builder(
              builder: (_) {
                final timeStates = _computeTimeStates(dayLessons);
                final signedCnt = dayLessons
                    .where((l) => _signStatusText(l) == 'Đã ký SĐB')
                    .length;
                final unsignedCnt = dayLessons
                    .where((l) => _signStatusText(l) == 'Chưa ký SĐB')
                    .length;
                final pastCnt = dayLessons
                    .where((l) =>
                        timeStates[l.uniqueKey]?.state == _LessonTimeState.past)
                    .length;
                final upcomingCnt = dayLessons
                    .where((l) {
                      final st = timeStates[l.uniqueKey]?.state;
                      return st == _LessonTimeState.next ||
                          st == _LessonTimeState.upcoming;
                    })
                    .length;
                LessonEntry? currentLesson;
                for (final l in dayLessons) {
                  if (timeStates[l.uniqueKey]?.state ==
                      _LessonTimeState.current) {
                    currentLesson = l;
                    break;
                  }
                }
                final extraParts = <String>[];
                if (currentLesson != null) {
                  extraParts.add(
                      'Đang dạy: Tiết ${currentLesson.tietTkb} (${currentLesson.lop})');
                } else {
                  if (pastCnt > 0) extraParts.add('Đã dạy: $pastCnt');
                  if (upcomingCnt > 0) extraParts.add('Sắp tới: $upcomingCnt');
                }
                final summaryText =
                    'Thứ $_selectedThu: ${dayLessons.length} tiết'
                    '${extraParts.isNotEmpty ? " • ${extraParts.join(" • ")}" : ""}'
                    ' • Đã ký: $signedCnt'
                    '${unsignedCnt > 0 ? " • Chưa ký: $unsignedCnt" : ""}';
                return Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFE0F2FE).withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF334155)
                          : const Color(0xFFBAE6FD),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.today_rounded,
                          size: 16,
                          color: isDark
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF0068B7)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          summaryText,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFFE2E8F0)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
          ],

          if (widget.data.lessons.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Icon(Icons.calendar_month_outlined,
                        size: 42, color: cs.onSurfaceVariant),
                    const SizedBox(height: 10),
                    const Text(
                      'Chưa có dữ liệu Thời khóa biểu offline.',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'TKB được cập nhật theo Lịch báo giảng (LBG). Đăng nhập ở tab vnEdu rồi bấm Đồng bộ để xem offline.',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: widget.onOpenVnEduWeb,
                      icon: const Icon(Icons.language_rounded),
                      label: const Text('Mở trang vnEdu'),
                    ),
                  ],
                ),
              ),
            )
          else if (dayLessons.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(Icons.event_available_rounded,
                        size: 38, color: cs.onSurfaceVariant),
                    const SizedBox(height: 8),
                    Text(
                      'Không có tiết dạy nào vào Thứ $_selectedThu.',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          else ...(() {
            final timeStates = _computeTimeStates(dayLessons);
            Widget buildCard(LessonEntry l) {
              final tNum =
                  int.tryParse(l.tietTkb.replaceAll(RegExp(r'\D'), '')) ?? 1;
              final timeRange =
                  widget.bellSettings.computePeriodTime(l.buoi, tNum);
              final hasAlarm = alarmKeys.contains(l.uniqueKey);
              final alarmLabel = hasAlarm
                  ? PeriodTimeRange.formatMinutes(
                      timeRange.startMinutes - widget.bellSettings.leadMinutes)
                  : '';
              final tsInfo = timeStates[l.uniqueKey] ??
                  (state: _LessonTimeState.upcoming, label: 'Sắp tới');
              return _LessonCard(
                lesson: l,
                statusLabel: _signStatusText(l),
                timeRangeLabel: timeRange.rangeLabel,
                alarmTimeLabel: alarmLabel,
                timeState: tsInfo.state,
                timeStateLabel: tsInfo.label,
                onTap: () => _openSignSheet(l),
              );
            }

            return <Widget>[
              if (morning.isNotEmpty) ...[
                const _SessionHeader(
                    title: 'Buổi Sáng', icon: Icons.wb_sunny_outlined),
                ...morning.map(buildCard),
              ],
              if (afternoon.isNotEmpty) ...[
                const SizedBox(height: 8),
                const _SessionHeader(
                    title: 'Buổi Chiều', icon: Icons.wb_twilight_rounded),
                ...afternoon.map(buildCard),
              ],
            ];
          })(),
        ],
      ),
    );
  }
}

class _SessionHeader extends StatelessWidget {
  final String title;
  final IconData icon;

  const _SessionHeader({required this.title, required this.icon});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerColor =
        isDark ? const Color(0xFF93C5FD) : const Color(0xFF1E3A8A);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 2),
      child: Row(
        children: [
          Icon(icon, size: 16, color: headerColor),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: headerColor,
            ),
          ),
        ],
      ),
    );
  }
}

class _LessonCard extends StatelessWidget {
  final LessonEntry lesson;
  final String statusLabel;
  final String timeRangeLabel;
  final String alarmTimeLabel;
  final _LessonTimeState timeState;
  final String timeStateLabel;
  final VoidCallback onTap;

  const _LessonCard({
    required this.lesson,
    required this.statusLabel,
    required this.timeRangeLabel,
    required this.alarmTimeLabel,
    required this.timeState,
    required this.timeStateLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bool isUnsigned = statusLabel == 'Chưa ký SĐB';
    final bool isSigned = statusLabel == 'Đã ký SĐB';
    final bool isCurrent = timeState == _LessonTimeState.current;
    final bool isNext = timeState == _LessonTimeState.next;
    final bool isPast = timeState == _LessonTimeState.past;

    final Color badgeColor = isUnsigned
        ? (isDark ? const Color(0xFFFBBF24) : const Color(0xFFC2410C))
        : (isSigned
            ? (isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D))
            : (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)));

    final Color currentAccent =
        isDark ? const Color(0xFF10B981) : const Color(0xFF059669);
    final Color nextAccent =
        isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
    final Color pastMuted =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final Color statePillBg = isCurrent
        ? currentAccent.withValues(alpha: isDark ? 0.28 : 0.16)
        : isNext
            ? nextAccent.withValues(alpha: isDark ? 0.24 : 0.14)
            : isPast
                ? pastMuted.withValues(alpha: isDark ? 0.18 : 0.12)
                : nextAccent.withValues(alpha: isDark ? 0.12 : 0.08);
    final Color statePillFg = isCurrent
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857))
        : isNext
            ? (isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1))
            : isPast
                ? pastMuted
                : (isDark ? const Color(0xFF93C5FD) : const Color(0xFF0284C7));

    final Color borderColor = isCurrent
        ? currentAccent
        : isUnsigned
            ? Colors.orange.withValues(alpha: 0.65)
            : isNext
                ? nextAccent.withValues(alpha: 0.75)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0));
    final double borderWidth = isCurrent ? 2.0 : (isNext ? 1.4 : 1.0);

    final Color? cardBg = isCurrent
        ? currentAccent.withValues(alpha: isDark ? 0.14 : 0.06)
        : isNext
            ? nextAccent.withValues(alpha: isDark ? 0.08 : 0.03)
            : null;

    final Color slotBoxBg = isCurrent
        ? currentAccent
        : isNext
            ? nextAccent.withValues(alpha: isDark ? 0.22 : 0.14)
            : isPast
                ? pastMuted.withValues(alpha: 0.12)
                : cs.primary.withValues(alpha: 0.08);
    final Color slotTietColor = isCurrent
        ? Colors.white
        : isNext
            ? nextAccent
            : isPast
                ? pastMuted
                : cs.primary;
    final Color slotLopColor = isCurrent
        ? Colors.white
        : isPast
            ? (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569))
            : cs.onSurface;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: borderColor,
          width: borderWidth,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Opacity(
          opacity: (isPast && !isUnsigned) ? 0.70 : 1.0,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 54,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: slotBoxBg,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(
                        'Tiết ${lesson.tietTkb}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                          color: slotTietColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        lesson.lop,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: slotLopColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.access_time_rounded,
                                  size: 13,
                                  color: isCurrent
                                      ? currentAccent
                                      : (isPast ? pastMuted : cs.primary)),
                              const SizedBox(width: 4),
                              Text(
                                timeRangeLabel,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: isCurrent
                                      ? currentAccent
                                      : (isPast ? pastMuted : cs.primary),
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: statePillBg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isCurrent
                                      ? Icons.play_circle_filled_rounded
                                      : isNext
                                          ? Icons.upcoming_rounded
                                          : isPast
                                              ? Icons.history_rounded
                                              : Icons.schedule_rounded,
                                  size: 11.5,
                                  color: statePillFg,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  timeStateLabel,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: statePillFg,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (alarmTimeLabel.isNotEmpty && !isPast)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF37021)
                                    .withValues(alpha: isDark ? 0.25 : 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.alarm_rounded,
                                      size: 11.5,
                                      color: isDark
                                          ? const Color(0xFFFDBA74)
                                          : const Color(0xFFC2410C)),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Báo $alarmTimeLabel',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? const Color(0xFFFDBA74)
                                          : const Color(0xFFC2410C),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            lesson.mon +
                                (lesson.phanMon.isNotEmpty
                                    ? ' (${lesson.phanMon})'
                                    : ''),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                isUnsigned
                                    ? Icons.pending_actions_rounded
                                    : (isSigned
                                        ? Icons.check_circle_rounded
                                        : Icons.schedule_rounded),
                                size: 12,
                                color: badgeColor,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                isUnsigned ? 'Chưa ký' : statusLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: badgeColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lesson.tenBai.isNotEmpty
                          ? lesson.tenBai
                          : '(Chưa nhập tên bài dạy)',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? const Color(0xFF7DD3FC)
                            : const Color(0xFF0369A1),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant,
                              ),
                              children: [
                                const TextSpan(text: 'Tiết PPCT: '),
                                TextSpan(
                                  text: lesson.ppctRaw.isNotEmpty
                                      ? lesson.ppctRaw
                                      : '—',
                                  style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? const Color(0xFFFDE68A)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                                TextSpan(text: '  •  ${lesson.ngayFull}'),
                              ],
                            ),
                          ),
                        ),
                        if (lesson.hasPpctIssue)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: Colors.red.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '⚠️ Lỗi PPCT',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: isDark
                                    ? const Color(0xFFFCA5A5)
                                    : Colors.red.shade700,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
