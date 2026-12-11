import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    final items = await AutoActivityLogService.loadLogs();
    if (!mounted) return;
    setState(() {
      _logs = items;
      _loading = false;
    });
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xóa toàn bộ nhật ký?'),
        content: const Text(
          'Hành động này sẽ xóa lịch sử các tác vụ tự động đã ghi trên máy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
            child: const Text('Xóa nhật ký'),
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

  void _copyLogs(List<AutoActivityLogEntry> items) {
    final buf = StringBuffer('NHẬT KÝ TỰ ĐỘNG - VNEDU TOOLS DNT\n');
    for (final e in items) {
      final d = _formatDate(e.timestamp);
      final t = _formatTime(e.timestamp);
      final st = e.status == 'error'
          ? '[LỖI]'
          : (e.status == 'warning' ? '[CẢNH BÁO]' : '[OK]');
      buf.writeln('$d $t $st [${AutoActivityLogService.categoryLabel(e.category)}] ${e.title}');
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
      case 'lbg':
        return Icons.edit_calendar_rounded;
      case 'sdb':
        return Icons.draw_rounded;
      case 'alarm':
        return Icons.alarm_on_rounded;
      case 'sync':
        return Icons.sync_rounded;
      case 'soket':
        return Icons.analytics_rounded;
      default:
        return Icons.auto_awesome_rounded;
    }
  }

  Color _categoryColor(String cat, bool isDark) {
    switch (cat) {
      case 'lbg':
        return isDark ? const Color(0xFF38BDF8) : const Color(0xFF0068B7);
      case 'sdb':
        return isDark ? const Color(0xFF34D399) : const Color(0xFF059669);
      case 'alarm':
        return isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
      case 'sync':
        return isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
      case 'soket':
        return isDark ? const Color(0xFF60A5FA) : const Color(0xFF0284C7);
      default:
        return isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final filtered = _selectedCategory == 'all'
        ? _logs
        : _logs.where((e) => e.category == _selectedCategory).toList();

    final filters = const [
      ('all', 'Tất cả'),
      ('lbg', 'LBG'),
      ('sdb', 'Ký SĐB'),
      ('sync', 'Đồng bộ'),
      ('alarm', 'Nhắc nhở'),
    ];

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
                    child: Text(
                      '${filtered.length} hoạt động tự động đã ghi',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Tải lại',
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Sao chép nhật ký',
                    onPressed: filtered.isEmpty ? null : () => _copyLogs(filtered),
                    icon: const Icon(Icons.copy_rounded, size: 18),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Xóa nhật ký',
                    onPressed: _logs.isEmpty ? null : _confirmClear,
                    icon: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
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
                        label: Text(f.$2),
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
                              'Chưa có nhật ký tự động nào.',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: cs.onSurface,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Khi phần mềm tự đồng bộ, tự tạo LBG tuần mới, khôi phục LBG hoặc tự ký SĐB, lịch sử sẽ được ghi lại tại đây.',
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
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
                        itemCount: filtered.length,
                        itemBuilder: (ctx, i) {
                          final e = filtered[i];
                          final dateLabel = _formatDate(e.timestamp);
                          final showDateHeader = i == 0 ||
                              _formatDate(filtered[i - 1].timestamp) !=
                                  dateLabel;
                          final catColor = _categoryColor(e.category, isDark);
                          final statusColor = e.status == 'error'
                              ? (isDark
                                  ? const Color(0xFFFCA5A5)
                                  : Colors.red.shade700)
                              : (e.status == 'warning'
                                  ? (isDark
                                      ? const Color(0xFFFCD34D)
                                      : Colors.amber.shade800)
                                  : (isDark
                                      ? const Color(0xFF6EE7B7)
                                      : Colors.green.shade700));
                          final statusIcon = e.status == 'error'
                              ? Icons.error_outline_rounded
                              : (e.status == 'warning'
                                  ? Icons.warning_amber_rounded
                                  : Icons.check_circle_outline_rounded);

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showDateHeader)
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: i == 0 ? 2 : 12,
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
                              Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: isDark
                                        ? const Color(0xFF334155)
                                        : const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(11),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: catColor.withValues(
                                              alpha: isDark ? 0.2 : 0.12),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Icon(
                                          _categoryIcon(e.category),
                                          size: 19,
                                          color: catColor,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    e.title,
                                                    style: const TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Icon(
                                                  statusIcon,
                                                  size: 16,
                                                  color: statusColor,
                                                ),
                                              ],
                                            ),
                                            if (e.detail.isNotEmpty) ...[
                                              const SizedBox(height: 3),
                                              Text(
                                                e.detail,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  color: cs.onSurfaceVariant,
                                                  height: 1.35,
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 7,
                                                      vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: catColor.withValues(
                                                        alpha: 0.12),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            8),
                                                  ),
                                                  child: Text(
                                                    AutoActivityLogService
                                                        .categoryLabel(
                                                            e.category),
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: catColor,
                                                    ),
                                                  ),
                                                ),
                                                const Spacer(),
                                                Text(
                                                  _formatTime(e.timestamp),
                                                  style: TextStyle(
                                                    fontSize: 11.5,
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
                                ),
                              ),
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
