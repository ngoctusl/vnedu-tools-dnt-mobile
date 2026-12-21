import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../app_version.dart';

class FreePeriodsScreen extends StatefulWidget {
  final int openTrigger;
  final Future<Map<String, dynamic>> Function(
    String action,
    Map<String, dynamic> payload,
  ) onBridgeCall;
  final VoidCallback onOpenVnEduWeb;

  const FreePeriodsScreen({
    super.key,
    required this.openTrigger,
    required this.onBridgeCall,
    required this.onOpenVnEduWeb,
  });

  @override
  State<FreePeriodsScreen> createState() => _FreePeriodsScreenState();
}

class _FreePeriodsScreenState extends State<FreePeriodsScreen> {
  static const String _cacheKey = 'dnt_free_periods_cache_v1';

  bool _loading = false;
  bool _loadingWeeks = false;
  String? _error;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  // Filters
  String _selectedGrade = 'all'; // 'all' | '6' | '7' | '8' | '9' ...
  String _selectedSession = 'all'; // 'all' | 'morning' | 'afternoon'
  int _selectedThu = 0; // 0 = all, 2..7
  String _selectedStatus = 'all'; // 'all' | 'no_lbg' | 'nghi'
  String _viewMode = 'class'; // 'class' | 'day'

  // Week data
  List<Map<String, dynamic>> _weeks = [];
  int _selectedTuan = 0;
  String _weekLabel = '';

  // Scan result
  List<Map<String, dynamic>> _classes = [];
  Map<String, String> _dayDates = {};
  int _totalClasses = 0;
  int _scannedClasses = 0;
  int _failedClasses = 0;
  String _scannedAt = '';
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _loadCache();
  }

  @override
  void didUpdateWidget(covariant FreePeriodsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTrigger != oldWidget.openTrigger && !_initialized) {
      _initialized = true;
      _loadWeeks();
    } else if (widget.openTrigger != oldWidget.openTrigger && _weeks.isEmpty) {
      _loadWeeks();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Map<String, dynamic> _unwrap(Map<String, dynamic> raw) {
    final inner = raw['result'];
    if (inner is Map<String, dynamic>) return inner;
    if (inner is Map) return Map<String, dynamic>.from(inner);
    return raw;
  }

  Future<void> _loadCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString(_cacheKey);
      if (str != null && str.isNotEmpty) {
        final decoded = jsonDecode(str);
        if (decoded is Map) {
          _applyScanResult(Map<String, dynamic>.from(decoded), save: false);
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCache(Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_cacheKey, jsonEncode(data));
    } catch (_) {}
  }

  Future<void> _loadWeeks() async {
    if (_loadingWeeks) return;
    setState(() => _loadingWeeks = true);
    try {
      final raw = await widget.onBridgeCall('MOBILE_LBG_GET_WEEKS', {});
      final res = _unwrap(raw);
      if (res['ok'] == true && res['weeks'] is List) {
        final list = (res['weeks'] as List)
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (mounted && list.isNotEmpty) {
          setState(() {
            _weeks = list;
            if (_selectedTuan == 0) {
              final cur = list.firstWhere(
                (w) => w['isCurrent'] == true || w['current'] == true,
                orElse: () => list.first,
              );
              _selectedTuan =
                  int.tryParse('${cur['tuan'] ?? cur['value'] ?? cur['id'] ?? 1}') ??
                      1;
              _weekLabel =
                  '${cur['label'] ?? cur['name'] ?? cur['ten_tuan'] ?? 'Tuần $_selectedTuan'}';
            }
          });
        }
      }
    } catch (_) {} finally {
      if (mounted) setState(() => _loadingWeeks = false);
    }
  }

  void _applyScanResult(Map<String, dynamic> res, {required bool save}) {
    final clsRaw = res['classes'];
    final list = clsRaw is List
        ? clsRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final ddRaw = res['dayDates'];
    final dd = <String, String>{};
    if (ddRaw is Map) {
      ddRaw.forEach((k, v) {
        if (v != null && v.toString().trim().isNotEmpty) {
          dd[k.toString()] = v.toString().trim();
        }
      });
    }

    final wksRaw = res['weeks'];
    List<Map<String, dynamic>> wks = _weeks;
    if (wksRaw is List && wksRaw.isNotEmpty) {
      wks = wksRaw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }

    if (!mounted) return;
    setState(() {
      _classes = list;
      _dayDates = dd;
      _weeks = wks;
      _selectedTuan =
          int.tryParse('${res['tuan'] ?? _selectedTuan}') ?? _selectedTuan;
      _weekLabel = '${res['weekLabel'] ?? _weekLabel}';
      _totalClasses = (res['totalClasses'] as num?)?.toInt() ?? list.length;
      _scannedClasses = (res['scannedClasses'] as num?)?.toInt() ?? list.length;
      _failedClasses = (res['failedClasses'] as num?)?.toInt() ?? 0;
      _scannedAt = '${res['scannedAt'] ?? ''}';
      _error = null;
    });
    if (save) {
      _saveCache(res);
    }
  }

  Future<void> _scanFreePeriods() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final raw = await widget.onBridgeCall('MOBILE_FREE_PERIODS_SCAN', {
        if (_selectedTuan > 0) 'tuan': _selectedTuan,
      });
      final res = _unwrap(raw);
      if (res['ok'] == true) {
        _applyScanResult(res, save: true);
        _showSnack(
          'Đã quét xong ${_scannedClasses}/$_totalClasses lớp (Tuần $_selectedTuan)',
        );
      } else {
        final msg = (res['error'] ??
                res['msg'] ??
                'Không quét được tiết trống. Hãy kiểm tra đăng nhập vnEdu.')
            .toString();
        if (mounted) setState(() => _error = msg);
        _showSnack(msg, isError: true);
      }
    } catch (e) {
      final msg = 'Lỗi quét tiết trống: $e';
      if (mounted) setState(() => _error = msg);
      _showSnack(msg, isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFFB91C1C) : null,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  List<String> get _availableGrades {
    final s = <String>{};
    for (final c in _classes) {
      final k = '${c['khoi'] ?? ''}'.trim();
      if (k.isNotEmpty) s.add(k);
    }
    final list = s.toList()
      ..sort((a, b) => (int.tryParse(a) ?? 0).compareTo(int.tryParse(b) ?? 0));
    return list;
  }

  bool _slotMatches(Map<String, dynamic> slot) {
    final thu = (slot['thu'] as num?)?.toInt() ?? 0;
    final status = '${slot['status'] ?? 'no_lbg'}';
    if (_selectedThu > 0 && thu != _selectedThu) return false;
    if (_selectedStatus != 'all' && status != _selectedStatus) return false;
    return true;
  }

  List<Map<String, dynamic>> _slotsFor(
    Map<String, dynamic> cls,
    String session,
  ) {
    final raw = session == 'morning' ? cls['morningFree'] : cls['afternoonFree'];
    if (raw is! List) return [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where(_slotMatches)
        .toList();
  }

  List<Map<String, dynamic>> get _filteredClasses {
    final q = _searchQuery.trim().toLowerCase();
    return _classes.where((c) {
      final grade = '${c['khoi'] ?? ''}'.trim();
      final name = '${c['name'] ?? ''}'.toLowerCase();
      if (_selectedGrade != 'all' && grade != _selectedGrade) return false;
      if (q.isNotEmpty && !name.contains(q)) return false;
      final m = _selectedSession == 'afternoon'
          ? const <Map<String, dynamic>>[]
          : _slotsFor(c, 'morning');
      final a = _selectedSession == 'morning'
          ? const <Map<String, dynamic>>[]
          : _slotsFor(c, 'afternoon');
      return m.isNotEmpty || a.isNotEmpty;
    }).toList();
  }

  Map<String, int> get _summaryStats {
    int classWithFree = 0;
    int noLbg = 0;
    int nghi = 0;
    for (final c in _filteredClasses) {
      final m = _selectedSession == 'afternoon'
          ? const <Map<String, dynamic>>[]
          : _slotsFor(c, 'morning');
      final a = _selectedSession == 'morning'
          ? const <Map<String, dynamic>>[]
          : _slotsFor(c, 'afternoon');
      final all = [...m, ...a];
      if (all.isNotEmpty) classWithFree++;
      for (final s in all) {
        if (s['status'] == 'nghi') {
          nghi++;
        } else {
          noLbg++;
        }
      }
    }
    return {
      'classes': classWithFree,
      'noLbg': noLbg,
      'nghi': nghi,
      'total': noLbg + nghi,
    };
  }

  String _formatSlotText(Map<String, dynamic> s, {bool includeDay = true}) {
    final thu = (s['thu'] as num?)?.toInt() ?? 0;
    final tiet = (s['tiet'] as num?)?.toInt() ?? 0;
    final status = '${s['status'] ?? 'no_lbg'}';
    final mon = '${s['mon'] ?? ''}'.trim();
    final prefix = includeDay ? 'T$thu - ' : '';
    if (status == 'nghi') {
      return mon.isNotEmpty
          ? '${prefix}Tiết $tiet (Nghỉ: $mon)'
          : '${prefix}Tiết $tiet (Nghỉ)';
    }
    return '${prefix}Tiết $tiet';
  }

  String _formatClassCopyText(Map<String, dynamic> c) {
    final name = '${c['name'] ?? ''}';
    final m = _selectedSession == 'afternoon'
        ? const <Map<String, dynamic>>[]
        : _slotsFor(c, 'morning');
    final a = _selectedSession == 'morning'
        ? const <Map<String, dynamic>>[]
        : _slotsFor(c, 'afternoon');
    final buf = StringBuffer('Lớp $name (${_weekLabel.isNotEmpty ? _weekLabel : 'Tuần $_selectedTuan'}):\n');
    if (m.isNotEmpty) {
      buf.writeln('• Sáng: ${m.map((s) => _formatSlotText(s)).join(', ')}');
    }
    if (a.isNotEmpty) {
      buf.writeln('• Chiều: ${a.map((s) => _formatSlotText(s)).join(', ')}');
    }
    return buf.toString().trim();
  }

  Future<void> _copySummary() async {
    final list = _filteredClasses;
    if (list.isEmpty) {
      _showSnack('Chưa có tiết trống nào để sao chép.');
      return;
    }
    final buf = StringBuffer(
      'DANH SÁCH TIẾT TRỐNG TOÀN TRƯỜNG (${_weekLabel.isNotEmpty ? _weekLabel : 'Tuần $_selectedTuan'})\n',
    );
    for (final c in list) {
      buf.writeln();
      buf.writeln(_formatClassCopyText(c));
    }
    await Clipboard.setData(ClipboardData(text: buf.toString().trim()));
    _showSnack('Đã sao chép danh sách tiết trống (${list.length} lớp)!');
  }

  String _formatScannedAt(String iso) {
    if (iso.isEmpty) return '';
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$h:$m $d/$mo';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final stats = _summaryStats;
    final filtered = _filteredClasses;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            const Flexible(
              child: Text(
                'Tìm tiết trống',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF0D9488).withValues(alpha: 0.45),
                ),
              ),
              child: const Text(
                'v$kAppVersion',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF14B8A6),
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sao chép danh sách',
            onPressed: _copySummary,
            icon: const Icon(Icons.copy_rounded),
          ),
          IconButton(
            tooltip: 'Quét lại toàn trường',
            onPressed: _loading ? null : _scanFreePeriods,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTopControls(isDark, cs),
          if (_classes.isNotEmpty) _buildSummaryRow(isDark, stats),
          if (_error != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFB91C1C).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: Color(0xFFF87171),
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.onOpenVnEduWeb,
                    child: const Text('Mở vnEdu'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading && _classes.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text(
                          'Đang quét LBG / SĐB tất cả các lớp...',
                          style: TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : _classes.isEmpty
                    ? _buildEmptyState(isDark, cs)
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              'Không có tiết trống khớp bộ lọc hiện tại.',
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                          )
                        : _viewMode == 'class'
                            ? _buildClassListView(filtered, isDark, cs)
                            : _buildDayGridView(filtered, isDark, cs),
          ),
        ],
      ),
    );
  }

  Widget _buildTopControls(bool isDark, ColorScheme cs) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final grades = _availableGrades;

    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _showWeekPicker,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_month_rounded,
                          size: 16,
                          color: Color(0xFF14B8A6),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _weekLabel.isNotEmpty
                                ? _weekLabel
                                : (_selectedTuan > 0
                                    ? 'Tuần $_selectedTuan'
                                    : 'Tuần hiện tại'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Icon(Icons.arrow_drop_down_rounded, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _loading ? null : _scanFreePeriods,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: _loading
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.radar_rounded, size: 16),
                label: Text(
                  _loading ? 'Đang quét...' : 'Quét tiết trống',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: const TextStyle(fontSize: 12.5),
                    decoration: InputDecoration(
                      hintText: 'Tìm lớp (vd: 7A1, 9A)...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 17),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 15),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: border),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(
                    value: 'class',
                    label: Text('Lớp', style: TextStyle(fontSize: 11.5)),
                  ),
                  ButtonSegment(
                    value: 'day',
                    label: Text('Thứ', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
                selected: {_viewMode},
                onSelectionChanged: (s) =>
                    setState(() => _viewMode = s.first),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip(
                  label: 'Cả ngày',
                  selected: _selectedSession == 'all',
                  onTap: () => setState(() => _selectedSession = 'all'),
                ),
                _chip(
                  label: 'Sáng',
                  selected: _selectedSession == 'morning',
                  color: const Color(0xFFF59E0B),
                  onTap: () => setState(() => _selectedSession = 'morning'),
                ),
                _chip(
                  label: 'Chiều',
                  selected: _selectedSession == 'afternoon',
                  color: const Color(0xFF6366F1),
                  onTap: () => setState(() => _selectedSession = 'afternoon'),
                ),
                const SizedBox(width: 6),
                _chip(
                  label: 'Tất cả trống',
                  selected: _selectedStatus == 'all',
                  onTap: () => setState(() => _selectedStatus = 'all'),
                ),
                _chip(
                  label: 'Chưa lên LBG',
                  selected: _selectedStatus == 'no_lbg',
                  color: const Color(0xFF0EA5E9),
                  onTap: () => setState(() => _selectedStatus = 'no_lbg'),
                ),
                _chip(
                  label: 'GV nghỉ',
                  selected: _selectedStatus == 'nghi',
                  color: const Color(0xFFEF4444),
                  onTap: () => setState(() => _selectedStatus = 'nghi'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip(
                  label: 'Mọi thứ',
                  selected: _selectedThu == 0,
                  onTap: () => setState(() => _selectedThu = 0),
                ),
                for (int d = 2; d <= 7; d++)
                  _chip(
                    label: 'T$d',
                    selected: _selectedThu == d,
                    onTap: () => setState(() => _selectedThu = d),
                  ),
                if (grades.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  _chip(
                    label: 'Mọi khối',
                    selected: _selectedGrade == 'all',
                    onTap: () => setState(() => _selectedGrade = 'all'),
                  ),
                  for (final g in grades)
                    _chip(
                      label: 'K$g',
                      selected: _selectedGrade == g,
                      color: const Color(0xFF10B981),
                      onTap: () => setState(() => _selectedGrade = g),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    Color? color,
    required VoidCallback onTap,
  }) {
    final c = color ?? const Color(0xFF0D9488);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? c.withValues(alpha: 0.22) : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? c : Colors.grey.withValues(alpha: 0.35),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? c : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryRow(bool isDark, Map<String, int> stats) {
    final timeTxt = _formatScannedAt(_scannedAt);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Row(
        children: [
          _kpiBadge(
            'Lớp trống',
            '${stats['classes']}/$_scannedClasses',
            const Color(0xFF14B8A6),
            isDark,
          ),
          const SizedBox(width: 6),
          _kpiBadge(
            'Chưa lên LBG',
            '${stats['noLbg']}',
            const Color(0xFF0EA5E9),
            isDark,
          ),
          const SizedBox(width: 6),
          _kpiBadge(
            'GV nghỉ',
            '${stats['nghi']}',
            const Color(0xFFEF4444),
            isDark,
          ),
          if (timeTxt.isNotEmpty) ...[
            const Spacer(),
            Text(
              _failedClasses > 0 ? '$timeTxt (lỗi $_failedClasses)' : timeTxt,
              style: TextStyle(
                fontSize: 10.5,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _kpiBadge(String label, String value, Color color, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.16 : 0.1),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: isDark
                  ? const Color(0xFFE2E8F0)
                  : const Color(0xFF334155),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(bool isDark, ColorScheme cs) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.event_available_rounded,
                size: 34,
                color: Color(0xFF14B8A6),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Chưa có dữ liệu tiết trống',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              'Bấm "Quét tiết trống" để kiểm tra toàn bộ các tiết buổi sáng, chiều của từng lớp chưa có GV lên LBG hoặc LBG ở trạng thái nghỉ.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loading ? null : _scanFreePeriods,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.radar_rounded),
              label: const Text('Quét tiết trống toàn trường'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClassListView(
    List<Map<String, dynamic>> list,
    bool isDark,
    ColorScheme cs,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
      itemCount: list.length,
      itemBuilder: (context, idx) {
        final c = list[idx];
        final name = '${c['name'] ?? ''}';
        final khoi = '${c['khoi'] ?? ''}';
        final m = _selectedSession == 'afternoon'
            ? const <Map<String, dynamic>>[]
            : _slotsFor(c, 'morning');
        final a = _selectedSession == 'morning'
            ? const <Map<String, dynamic>>[]
            : _slotsFor(c, 'afternoon');
        final total = m.length + a.length;

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'Lớp $name',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: Color(0xFF2DD4BF),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (khoi.isNotEmpty)
                      Text(
                        'Khối $khoi',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    const Spacer(),
                    Text(
                      '$total tiết trống',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF38BDF8),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Sao chép lớp $name',
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: _formatClassCopyText(c)),
                        );
                        _showSnack('Đã sao chép tiết trống lớp $name');
                      },
                    ),
                  ],
                ),
                if (m.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildSessionSection(
                    title: 'Buổi sáng (${m.length})',
                    icon: Icons.wb_sunny_rounded,
                    accent: const Color(0xFFF59E0B),
                    slots: m,
                    isDark: isDark,
                  ),
                ],
                if (a.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  _buildSessionSection(
                    title: 'Buổi chiều (${a.length})',
                    icon: Icons.nights_stay_rounded,
                    accent: const Color(0xFF818CF8),
                    slots: a,
                    isDark: isDark,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSessionSection({
    required String title,
    required IconData icon,
    required Color accent,
    required List<Map<String, dynamic>> slots,
    required bool isDark,
  }) {
    // Group by thu
    final byThu = <int, List<Map<String, dynamic>>>{};
    for (final s in slots) {
      final thu = (s['thu'] as num?)?.toInt() ?? 0;
      byThu.putIfAbsent(thu, () => []).add(s);
    }
    final sortedDays = byThu.keys.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: accent),
            const SizedBox(width: 5),
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final d in sortedDays)
              for (final s in byThu[d]!) _buildSlotPill(d, s, isDark),
          ],
        ),
      ],
    );
  }

  Widget _buildSlotPill(int thu, Map<String, dynamic> s, bool isDark) {
    final tiet = (s['tiet'] as num?)?.toInt() ?? 0;
    final isNghi = s['status'] == 'nghi';
    final mon = '${s['mon'] ?? ''}'.trim();
    final reason = '${s['reason'] ?? ''}'.trim();
    final color = isNghi ? const Color(0xFFEF4444) : const Color(0xFF0EA5E9);

    final label = isNghi
        ? (mon.isNotEmpty ? 'T$thu • Tiết $tiet (Nghỉ: $mon)' : 'T$thu • Tiết $tiet (Nghỉ)')
        : 'T$thu • Tiết $tiet';

    return Tooltip(
      message: reason.isNotEmpty ? reason : (isNghi ? 'LBG trạng thái nghỉ' : 'Chưa có GV lên LBG'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: isDark ? 0.18 : 0.1),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: isNghi
                ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
                : (isDark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1)),
          ),
        ),
      ),
    );
  }

  Widget _buildDayGridView(
    List<Map<String, dynamic>> list,
    bool isDark,
    ColorScheme cs,
  ) {
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    final days = _selectedThu > 0 ? [_selectedThu] : [2, 3, 4, 5, 6, 7];

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 24),
      itemCount: days.length,
      itemBuilder: (context, idx) {
        final thu = days[idx];
        final dateStr = _dayDates['$thu'] ?? '';
        final morningMap = <int, List<Map<String, dynamic>>>{};
        final afternoonMap = <int, List<Map<String, dynamic>>>{};

        for (final c in list) {
          final cname = '${c['name'] ?? ''}';
          if (_selectedSession != 'afternoon') {
            for (final s in _slotsFor(c, 'morning')) {
              if ((s['thu'] as num?)?.toInt() == thu) {
                final t = (s['tiet'] as num?)?.toInt() ?? 0;
                morningMap.putIfAbsent(t, () => []).add({
                  'class': cname,
                  'status': s['status'],
                  'mon': s['mon'],
                });
              }
            }
          }
          if (_selectedSession != 'morning') {
            for (final s in _slotsFor(c, 'afternoon')) {
              if ((s['thu'] as num?)?.toInt() == thu) {
                final t = (s['tiet'] as num?)?.toInt() ?? 0;
                afternoonMap.putIfAbsent(t, () => []).add({
                  'class': cname,
                  'status': s['status'],
                  'mon': s['mon'],
                });
              }
            }
          }
        }

        if (morningMap.isEmpty && afternoonMap.isEmpty) {
          return const SizedBox.shrink();
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                dateStr.isNotEmpty ? 'Thứ $thu ($dateStr)' : 'Thứ $thu',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (morningMap.isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildDaySessionRows(
                  'Buổi sáng',
                  const Color(0xFFF59E0B),
                  morningMap,
                  isDark,
                ),
              ],
              if (afternoonMap.isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildDaySessionRows(
                  'Buổi chiều',
                  const Color(0xFF818CF8),
                  afternoonMap,
                  isDark,
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildDaySessionRows(
    String label,
    Color accent,
    Map<int, List<Map<String, dynamic>>> map,
    bool isDark,
  ) {
    final periods = map.keys.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: accent,
          ),
        ),
        const SizedBox(height: 4),
        for (final t in periods)
          Padding(
            padding: const EdgeInsets.only(bottom: 5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    'Tiết $t:',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: map[t]!.map((item) {
                      final isNghi = item['status'] == 'nghi';
                      final c = isNghi
                          ? const Color(0xFFEF4444)
                          : const Color(0xFF0EA5E9);
                      final name = '${item['class']}';
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.withValues(alpha: isDark ? 0.18 : 0.1),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: c.withValues(alpha: 0.45)),
                        ),
                        child: Text(
                          isNghi ? '$name (Nghỉ)' : name,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isNghi
                                ? (isDark
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFB91C1C))
                                : (isDark
                                    ? const Color(0xFF7DD3FC)
                                    : const Color(0xFF0369A1)),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _showWeekPicker() async {
    if (_weeks.isEmpty) {
      await _loadWeeks();
    }
    final items = _weeks.isNotEmpty
        ? _weeks
        : List.generate(
            35,
            (i) => {'tuan': i + 1, 'label': 'Tuần ${i + 1}'},
          );
    if (!mounted) return;
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return ListView.builder(
          shrinkWrap: true,
          itemCount: items.length,
          itemBuilder: (ctx, i) {
            final w = items[i];
            final tuan =
                int.tryParse('${w['tuan'] ?? w['value'] ?? w['id'] ?? i + 1}') ??
                    (i + 1);
            final lbl = '${w['label'] ?? w['name'] ?? w['ten_tuan'] ?? 'Tuần $tuan'}';
            final isSel = tuan == _selectedTuan;
            return ListTile(
              dense: true,
              title: Text(
                lbl,
                style: TextStyle(
                  fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
                  color: isSel ? const Color(0xFF14B8A6) : null,
                ),
              ),
              trailing: isSel
                  ? const Icon(Icons.check_rounded, color: Color(0xFF14B8A6))
                  : null,
              onTap: () => Navigator.pop(ctx, {'tuan': tuan, 'label': lbl}),
            );
          },
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedTuan = picked['tuan'] as int;
        _weekLabel = picked['label'] as String;
      });
      await _scanFreePeriods();
    }
  }
}
