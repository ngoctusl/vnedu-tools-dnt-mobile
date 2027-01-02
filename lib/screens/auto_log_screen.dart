import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_version.dart';
import '../services/auto_activity_log_service.dart';

class AutoLogScreen extends StatefulWidget {
  final int refreshTrigger;

  const AutoLogScreen({
    super.key,
    this.refreshTrigger = 0,
  });

  @override
  State<AutoLogScreen> createState() => _AutoLogScreenState();
}

class _AutoLogScreenState extends State<AutoLogScreen> {
  List<AutoActivityLogEntry> _logs = const [];
  bool _loading = true;
  String _selectedCategory = 'all';
  bool _groupByFeature = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AutoLogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshTrigger != widget.refreshTrigger) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final items = await AutoActivityLogService.loadLogs();
      if (!mounted) return;
      setState(() {
        _logs = items;
      });
    } catch (_) {
      // Bỏ qua lỗi đọc log cục bộ để không treo màn hình
    } finally {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _confirmClearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa toàn bộ nhật ký?'),
        content: const Text(
          'Hành động này sẽ xóa lịch sử tất cả các tác vụ tự động đã ghi trên máy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: const Text('Xóa tất cả'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await AutoActivityLogService.clearLogs();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Đã xóa toàn bộ nhật ký tự động.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _confirmClearCategory(String category) async {
    final label = AutoActivityLogService.categoryLabel(category);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Xóa nhật ký "$label"?'),
        content: Text('Chỉ xóa các mục thuộc chức năng $label.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: const Text('Xóa nhóm'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await AutoActivityLogService.clearCategory(category);
      await _load();
    }
  }

  void _copyLogs(List<AutoActivityLogEntry> items) {
    final buf = StringBuffer('NHẬT KÝ TỰ ĐỘNG - VNEDU TOOLS DNT\n');
    for (final e in items) {
      final d = _formatDate(e.timestamp);
      final t = _formatTime(e.timestamp);
      final st = e.status == 'error'
          ? '[LỖI]'
          : (e.status == 'warning' ? '[CẢNH BÁO]' : '[OK]');
      buf.writeln(
          '$d $t $st [${AutoActivityLogService.categoryLabel(e.category)}] ${e.title}');
      if (e.detail.isNotEmpty) {
        buf.writeln('  → ${e.detail}');
      }
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã sao chép nhật ký tự động!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// Tự động gom các mục trùng việc trong cùng ngày (kể cả dữ liệu cũ đã lưu trước đó)
  List<AutoActivityLogEntry> _coalesceLogs(List<AutoActivityLogEntry> raw) {
    final map = <String, AutoActivityLogEntry>{};
    final orderedKeys = <String>[];
    for (final e in raw) {
      final dayKey = '${e.timestamp.year}-${e.timestamp.month}-${e.timestamp.day}';
      final tNorm = e.title.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final key = (e.category == 'sync' && e.status == 'success')
          ? '$dayKey||sync||success'
          : '$dayKey||${e.category}||${e.status}||$tNorm';
      if (!map.containsKey(key)) {
        map[key] = e;
        orderedKeys.add(key);
      } else {
        final prev = map[key]!;
        final latestTs = prev.timestamp.isAfter(e.timestamp) ? prev.timestamp : e.timestamp;
        final prevEarliest = prev.firstTimestamp ?? prev.timestamp;
        final curEarliest = e.firstTimestamp ?? e.timestamp;
        final earliestTs = prevEarliest.isBefore(curEarliest) ? prevEarliest : curEarliest;
        String mergedDetail = prev.detail;
        if (e.detail.isNotEmpty && !mergedDetail.contains(e.detail)) {
          final lines = <String>[
            ...mergedDetail.split('\n').where((l) => l.trim().isNotEmpty),
            ...e.detail.split('\n').where((l) => l.trim().isNotEmpty),
          ];
          mergedDetail = lines.take(4).join('\n');
        }
        map[key] = AutoActivityLogEntry(
          id: prev.id,
          timestamp: latestTs,
          firstTimestamp: earliestTs,
          category: prev.category,
          title: prev.title,
          detail: mergedDetail,
          status: prev.status,
          count: prev.count + e.count,
        );
      }
    }
    return orderedKeys.map((k) => map[k]!).toList();
  }

  void _copyErrorReport(List<AutoActivityLogEntry> errors) {
    final buf = StringBuffer(
      'BÁO LỖI HỆ THỐNG - VNEDU TOOLS DNT (v$kAppVersion)\n'
      'Tổng số lỗi: ${errors.fold<int>(0, (s, e) => s + e.count)} lần (${errors.length} nhóm)\n'
      '----------------------------------------\n',
    );
    for (final e in errors) {
      final d = _formatDate(e.timestamp);
      final t = _formatTime(e.timestamp);
      final cnt = e.count > 1 ? ' (×${e.count} lần)' : '';
      buf.writeln('$d $t [${AutoActivityLogService.categoryLabel(e.category)}] ${e.title}$cnt');
      if (e.detail.isNotEmpty) {
        buf.writeln('  → ${e.detail.replaceAll('\n', '\n    ')}');
      }
    }
    Clipboard.setData(ClipboardData(text: buf.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Đã sao chép nhật ký báo lỗi — bạn có thể dán gửi ngay!'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  String _formatTime(DateTime dt) =>
      '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';

  String _formatDate(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    if (d == today) return 'Hôm nay';
    if (d == today.subtract(const Duration(days: 1))) return 'Hôm qua';
    return '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
  }

  IconData _categoryIcon(String cat) {
    switch (cat) {
      case 'error':
        return Icons.bug_report_rounded;
      case 'sdb':
        return Icons.draw_rounded;
      case 'kyso':
        return Icons.verified_rounded;
      case 'lbg':
        return Icons.edit_calendar_rounded;
      case 'giaoan':
        return Icons.menu_book_rounded;
      case 'soket':
        return Icons.analytics_rounded;
      case 'alarm':
        return Icons.alarm_on_rounded;
      case 'sync':
        return Icons.sync_rounded;
      default:
        return Icons.auto_awesome_rounded;
    }
  }

  Color _categoryColor(String cat, bool isDark) {
    switch (cat) {
      case 'error':
        return isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
      case 'sdb':
        return isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
      case 'kyso':
        return isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
      case 'lbg':
        return isDark ? const Color(0xFF38BDF8) : const Color(0xFF0068B7);
      case 'giaoan':
        return isDark ? const Color(0xFF34D399) : const Color(0xFF10B981);
      case 'soket':
        return isDark ? const Color(0xFF60A5FA) : const Color(0xFF0284C7);
      case 'alarm':
        return isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
      case 'sync':
        return isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
      default:
        return isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    }
  }

  Widget _buildLogRow(
    AutoActivityLogEntry e,
    ColorScheme cs,
    bool isDark, {
    bool showCategoryChip = true,
  }) {
    final catColor = _categoryColor(e.category, isDark);
    final statusColor = e.status == 'error'
        ? (isDark ? const Color(0xFFFCA5A5) : Colors.red.shade700)
        : (e.status == 'warning'
            ? (isDark ? const Color(0xFFFCD34D) : Colors.amber.shade800)
            : (isDark ? const Color(0xFF6EE7B7) : Colors.green.shade700));
    final statusIcon = e.status == 'error'
        ? Icons.error_outline_rounded
        : (e.status == 'warning'
            ? Icons.warning_amber_rounded
            : Icons.check_circle_outline_rounded);

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showCategoryChip) ...[
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: catColor.withValues(alpha: isDark ? 0.2 : 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(_categoryIcon(e.category), size: 18, color: catColor),
            ),
            const SizedBox(width: 9),
          ] else ...[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(statusIcon, size: 17, color: statusColor),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.title,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (e.count > 1) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: isDark ? 0.25 : 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '×${e.count}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: catColor,
                          ),
                        ),
                      ),
                    ],
                    if (showCategoryChip) ...[
                      const SizedBox(width: 6),
                      Icon(statusIcon, size: 15, color: statusColor),
                    ],
                  ],
                ),
                if (e.detail.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    e.detail,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 5),
                Row(
                  children: [
                    if (showCategoryChip)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          AutoActivityLogService.categoryLabel(e.category),
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: catColor,
                          ),
                        ),
                      ),
                    const Spacer(),
                    Text(
                      e.count > 1 && e.firstTimestamp != null
                          ? '${_formatDate(e.timestamp)} • ${_formatTime(e.firstTimestamp!)} → ${_formatTime(e.timestamp)}'
                          : '${_formatDate(e.timestamp)} • ${_formatTime(e.timestamp)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final coalescedLogs = _coalesceLogs(_logs);
    final countsByCat = <String, int>{};
    int errorCount = 0;
    for (final e in coalescedLogs) {
      countsByCat[e.category] = (countsByCat[e.category] ?? 0) + 1;
      if (e.category == 'error' || e.status == 'error') {
        errorCount++;
      }
    }

    final filtered = _selectedCategory == 'all'
        ? coalescedLogs
        : (_selectedCategory == 'error'
            ? coalescedLogs
                .where((e) => e.category == 'error' || e.status == 'error')
                .toList()
            : coalescedLogs
                .where((e) => e.category == _selectedCategory)
                .toList());

    final filters = [
      ('all', 'Tất cả (${coalescedLogs.length})'),
      ('error', 'Báo lỗi ($errorCount)'),
      ('sdb', 'Ký SĐB (${countsByCat['sdb'] ?? 0})'),
      ('kyso', 'Ký số SĐB (${countsByCat['kyso'] ?? 0})'),
      ('lbg', 'LBG (${countsByCat['lbg'] ?? 0})'),
      ('giaoan', 'Giáo án (${countsByCat['giaoan'] ?? 0})'),
      ('soket', 'Sơ kết (${countsByCat['soket'] ?? 0})'),
      ('alarm', 'Nhắc nhở (${countsByCat['alarm'] ?? 0})'),
      ('sync', 'Đồng bộ (${countsByCat['sync'] ?? 0})'),
    ];

    // Group entries by category in logical feature order
    final groupedKeys = <String>[];
    final groupedMap = <String, List<AutoActivityLogEntry>>{};
    for (final e in filtered) {
      groupedMap.putIfAbsent(e.category, () => []).add(e);
    }
    for (final cat in AutoActivityLogService.orderedCategories) {
      if ((groupedMap[cat] ?? const []).isNotEmpty) {
        groupedKeys.add(cat);
      }
    }
    for (final cat in groupedMap.keys) {
      if (!groupedKeys.contains(cat)) groupedKeys.add(cat);
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          color: cs.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${filtered.length} hành động đã hoàn thiện',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                        Text(
                          _groupByFeature
                              ? 'Đang gom theo ${groupedKeys.length} nhóm chức năng'
                              : 'Đang xếp theo trình tự thời gian',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ActionChip(
                    avatar: Icon(
                      _groupByFeature
                          ? Icons.workspaces_rounded
                          : Icons.schedule_rounded,
                      size: 15,
                    ),
                    label: Text(
                      _groupByFeature ? 'Theo nhóm' : 'Thời gian',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        setState(() => _groupByFeature = !_groupByFeature),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Tải lại',
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Sao chép nhật ký',
                    onPressed:
                        filtered.isEmpty ? null : () => _copyLogs(filtered),
                    icon: const Icon(Icons.copy_rounded, size: 17),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Xóa tất cả nhật ký',
                    onPressed: _logs.isEmpty ? null : _confirmClearAll,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: _logs.isEmpty ? null : Colors.red.shade400,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: filters.map((f) {
                    final selected = _selectedCategory == f.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(f.$2, style: const TextStyle(fontSize: 12)),
                        selected: selected,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = f.$1),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        if (_selectedCategory == 'error' && filtered.isNotEmpty)
          Container(
            margin: const EdgeInsets.fromLTRB(12, 6, 12, 2),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: isDark ? 0.16 : 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.bug_report_rounded,
                    size: 18, color: Colors.red.shade600),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Nhật ký báo lỗi hệ thống (tự ghi khi app hoặc tác vụ gặp lỗi)',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _copyErrorReport(filtered),
                  icon: const Icon(Icons.copy_all_rounded, size: 15),
                  label: const Text('Chép lỗi', style: TextStyle(fontSize: 11.5)),
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : filtered.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.history_toggle_off_rounded,
                              size: 48,
                              color: cs.onSurfaceVariant.withValues(alpha: 0.5),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Chưa có nhật ký nào ở mục này.',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Mọi hành động tự động và thao tác đã hoàn thiện (Ký SĐB, Ký số SmartCA, LBG, Giáo án, Sơ kết GVCN, Nhắc nhở, Đồng bộ) sẽ tự động được gom theo từng chức năng tại đây.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _groupByFeature
                          ? ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                              itemCount: groupedKeys.length,
                              itemBuilder: (ctx, idx) {
                                final cat = groupedKeys[idx];
                                final entries = groupedMap[cat]!;
                                final catColor = _categoryColor(cat, isDark);
                                final latest = entries.first;

                                return Card(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    side: BorderSide(
                                      color: catColor.withValues(
                                          alpha: isDark ? 0.45 : 0.3),
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Theme(
                                    data: Theme.of(context).copyWith(
                                      dividerColor: Colors.transparent,
                                    ),
                                    child: ExpansionTile(
                                      initiallyExpanded: idx < 2 ||
                                          _selectedCategory != 'all',
                                      leading: Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: catColor.withValues(
                                              alpha: isDark ? 0.22 : 0.13),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Icon(
                                          _categoryIcon(cat),
                                          color: catColor,
                                          size: 20,
                                        ),
                                      ),
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              AutoActivityLogService
                                                  .categoryLabel(cat),
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: catColor.withValues(
                                                  alpha: 0.14),
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            child: Text(
                                              '${entries.length}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: catColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      subtitle: Text(
                                        'Gần nhất: ${_formatDate(latest.timestamp)} ${_formatTime(latest.timestamp)} • ${latest.title}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'Xóa nhóm này',
                                            visualDensity:
                                                VisualDensity.compact,
                                            icon: Icon(
                                              Icons.delete_sweep_outlined,
                                              size: 18,
                                              color: Colors.red.shade400,
                                            ),
                                            onPressed: () =>
                                                _confirmClearCategory(cat),
                                          ),
                                          const Icon(Icons.expand_more_rounded),
                                        ],
                                      ),
                                      childrenPadding:
                                          const EdgeInsets.fromLTRB(
                                              10, 0, 10, 10),
                                      children: entries
                                          .map((e) => _buildLogRow(
                                                e,
                                                cs,
                                                isDark,
                                                showCategoryChip: false,
                                              ))
                                          .toList(),
                                    ),
                                  ),
                                );
                              },
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                              itemCount: filtered.length,
                              itemBuilder: (ctx, i) {
                                final e = filtered[i];
                                final dateLabel = _formatDate(e.timestamp);
                                final showDateHeader = i == 0 ||
                                    _formatDate(filtered[i - 1].timestamp) !=
                                        dateLabel;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (showDateHeader)
                                      Padding(
                                        padding: EdgeInsets.only(
                                          top: i == 0 ? 2 : 10,
                                          bottom: 6,
                                          left: 4,
                                        ),
                                        child: Text(
                                          dateLabel,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    _buildLogRow(e, cs, isDark,
                                        showCategoryChip: true),
                                  ],
                                );
                              },
                            ),
                    ),
        ),
      ],
    );
  }
}
