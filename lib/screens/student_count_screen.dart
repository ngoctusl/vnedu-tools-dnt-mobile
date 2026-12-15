import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/background_permission_service.dart';
import '../services/daily_reminder_service.dart';
import '../services/extension_storage_service.dart';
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

class StudentCountScreen extends StatefulWidget {
  final OfflineDashboardData data;

  const StudentCountScreen({
    super.key,
    required this.data,
  });

  @override
  State<StudentCountScreen> createState() => _StudentCountScreenState();
}

class _StudentCountScreenState extends State<StudentCountScreen> {
  static const String _historyKey = 'dnt_student_count_history_v1';
  static const String _lastClassKey = 'dnt_student_count_last_class_v1';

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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF151C2C) : Colors.white;
    final borderColor = isDark ? const Color(0xFF263248) : const Color(0xFFE2E8F0);
    final mutedText = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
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
            ],
          ),
        ),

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
}
