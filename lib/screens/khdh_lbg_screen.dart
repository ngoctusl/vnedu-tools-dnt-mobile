import 'package:flutter/material.dart';
import '../services/offline_cache_service.dart';

class KhdhLbgScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final Future<void> Function(String uniqueKey, LocalLbgEdit edit)
      onSaveLocalEdit;
  final Future<void> Function(String uniqueKey)? onDeleteLocalEdit;
  final Future<void> Function() onSyncLbgFromWeb;
  final VoidCallback? onOpenKhdhAnalyzer;

  const KhdhLbgScreen({
    super.key,
    required this.data,
    required this.onSaveLocalEdit,
    this.onDeleteLocalEdit,
    required this.onSyncLbgFromWeb,
    this.onOpenKhdhAnalyzer,
  });

  @override
  State<KhdhLbgScreen> createState() => _KhdhLbgScreenState();
}

class _KhdhLbgScreenState extends State<KhdhLbgScreen> {
  String _selectedWeek = '';
  String _selectedClass = 'ALL';
  bool _onlyIssues = false;

  @override
  void initState() {
    super.initState();
    _syncDefaultWeek();
  }

  @override
  void didUpdateWidget(covariant KhdhLbgScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final weeks = _availableWeeks;
    if (_selectedWeek.isEmpty ||
        (_selectedWeek != 'ALL' && !weeks.contains(_selectedWeek))) {
      _syncDefaultWeek();
    }
  }

  List<String> get _availableWeeks {
    final weeks = widget.data.lessons
        .map((l) => l.weekKey)
        .where((w) => w.isNotEmpty)
        .toSet()
        .toList()
      ..sort((a, b) {
        final na = int.tryParse(a.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final nb = int.tryParse(b.replaceAll(RegExp(r'\D'), '')) ?? 0;
        return na.compareTo(nb);
      });
    return weeks;
  }

  void _syncDefaultWeek() {
    final weeks = _availableWeeks;
    if (weeks.isEmpty) {
      _selectedWeek = 'ALL';
      return;
    }
    final now = DateTime.now();
    final ddMm =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    for (final l in widget.data.lessons) {
      if (l.ngayFull.contains(ddMm) || l.ngay.contains(ddMm)) {
        _selectedWeek = l.weekKey;
        return;
      }
    }
    if (widget.data.unsignedAlerts.isNotEmpty) {
      final w = widget.data.unsignedAlerts.first.tuan.toString();
      final match = weeks.where((k) => k.replaceAll(RegExp(r'\D'), '') == w);
      if (match.isNotEmpty) {
        _selectedWeek = match.first;
        return;
      }
    }
    _selectedWeek = weeks.last;
  }

  Future<void> _openEditLessonSheet(LessonEntry lesson) async {
    final ppctCtrl = TextEditingController(text: lesson.ppctRaw);
    final tenBaiCtrl = TextEditingController(text: lesson.tenBai);
    final ghiChuCtrl = TextEditingController(text: lesson.ghiChu);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          14,
          16,
          16 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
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
              Text(
                'Chi tiết KHDH • ${lesson.mon} (${lesson.lop})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tuần ${lesson.weekKey.replaceAll(RegExp(r'\D'), '')} • Thứ ${lesson.thuNum} (${lesson.ngayFull}) • Tiết ${lesson.tietTkb}',
                style: TextStyle(fontSize: 12.5, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
              if (lesson.hasPpctIssue) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '⚠️ ${lesson.ppctIssueMessage ?? "Nghi ngờ nhảy tiết PPCT"}',
                    style: TextStyle(color: Theme.of(ctx).brightness == Brightness.dark ? const Color(0xFFFCA5A5) : Colors.red.shade800, fontSize: 12),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: ppctCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tiết PPCT',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tenBaiCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Tên bài dạy / Nội dung',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ghiChuCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú',
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  if (widget.data.localEdits.containsKey(lesson.uniqueKey) &&
                      widget.onDeleteLocalEdit != null) ...[
                    OutlinedButton.icon(
                      onPressed: () async {
                        await widget.onDeleteLocalEdit!(lesson.uniqueKey);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: const Text('Xóa ghi chú'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () async {
                        final now = DateTime.now();
                        final stamp =
                            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
                        await widget.onSaveLocalEdit(
                          lesson.uniqueKey,
                          LocalLbgEdit(
                            ppctRaw: ppctCtrl.text.trim(),
                            tenBai: tenBaiCtrl.text.trim(),
                            ghiChu: ghiChuCtrl.text.trim(),
                            updatedAt: stamp,
                          ),
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Lưu ghi chú vào máy'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final weeks = _availableWeeks;

    final classes = widget.data.lessons
        .map((l) => l.lop)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final currentWeekValue =
        (_selectedWeek == 'ALL' || weeks.contains(_selectedWeek))
            ? _selectedWeek
            : (weeks.isNotEmpty ? weeks.last : 'ALL');

    final filtered = widget.data.lessons.where((l) {
      if (currentWeekValue != 'ALL' && l.weekKey != currentWeekValue) {
        return false;
      }
      if (_selectedClass != 'ALL' && l.lop != _selectedClass) return false;
      if (_onlyIssues && !l.hasPpctIssue) return false;
      return true;
    }).toList();

    return Column(
      children: [
        // Filter bar
        Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          color: cs.surface,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: currentWeekValue,
                      isDense: true,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Tuần',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('Tất cả tuần')),
                        ...weeks.map(
                          (w) => DropdownMenuItem(
                            value: w,
                            child: Text(
                                'Tuần ${w.replaceAll(RegExp(r'\D'), '')}'),
                          ),
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedWeek = v ?? 'ALL'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _selectedClass == 'ALL' ||
                              classes.contains(_selectedClass)
                          ? _selectedClass
                          : 'ALL',
                      isDense: true,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Lớp',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      items: [
                        const DropdownMenuItem(
                            value: 'ALL', child: Text('Tất cả lớp')),
                        ...classes.map(
                          (c) => DropdownMenuItem(value: c, child: Text(c)),
                        ),
                      ],
                      onChanged: (v) =>
                          setState(() => _selectedClass = v ?? 'ALL'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: 'Đồng bộ Lịch báo giảng',
                    onPressed: widget.onSyncLbgFromWeb,
                    icon: const Icon(Icons.sync_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilterChip(
                    selected: _onlyIssues,
                    label: Text(
                        'Lỗi PPCT (${widget.data.ppctIssueCount})'),
                    onSelected: (v) => setState(() => _onlyIssues = v),
                  ),
                  const SizedBox(width: 8),
                  if (widget.onOpenKhdhAnalyzer != null)
                    FilledButton.tonalIcon(
                      onPressed: widget.onOpenKhdhAnalyzer,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        backgroundColor: isDark
                            ? const Color(0xFF0068B7).withValues(alpha: 0.28)
                            : const Color(0xFFE0F2FE),
                        foregroundColor: isDark
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF0068B7),
                        textStyle: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                      icon: const Icon(Icons.fact_check_rounded, size: 17),
                      label: const Text('Phân tích KHDH'),
                    ),
                  const Spacer(),
                  Text(
                    '${filtered.length} tiết',
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Lesson list
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      widget.data.lessons.isEmpty
                          ? 'Chưa có dữ liệu Lịch báo giảng offline.\nHãy đăng nhập vnEdu và bấm nút Đồng bộ ở góc trên.'
                          : 'Không có tiết học nào khớp bộ lọc.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final l = filtered[i];
                    final isEdited =
                        widget.data.localEdits.containsKey(l.uniqueKey);
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: l.hasPpctIssue
                              ? Colors.red.shade300
                              : (isEdited
                                  ? Colors.blue.shade300
                                  : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0))),
                        ),
                      ),
                      child: ListTile(
                        onTap: () => _openEditLessonSheet(l),
                        title: Row(
                          children: [
                            Text(
                              'T${l.weekKey.replaceAll(RegExp(r'\D'), '')} • Thứ ${l.thuNum} • ${l.lop}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13.5,
                              ),
                            ),
                            const Spacer(),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: l.hasPpctIssue
                                    ? Colors.red.withValues(alpha: 0.1)
                                    : cs.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'PPCT: ${l.ppctRaw.isNotEmpty ? l.ppctRaw : "?"}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: l.hasPpctIssue
                                      ? (isDark ? const Color(0xFFFCA5A5) : Colors.red.shade800)
                                      : cs.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${l.mon}: ${l.tenBai.isNotEmpty ? l.tenBai : "(Chưa có tên bài)"}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5),
                              ),
                              if (isEdited)
                                Text(
                                  '✏️ Đã lưu ghi chú trên máy',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark ? const Color(0xFF7DD3FC) : Colors.blue.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (l.hasPpctIssue)
                                Text(
                                  '⚠️ ${l.ppctIssueMessage ?? "Nhảy tiết PPCT"}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark ? const Color(0xFFFCA5A5) : Colors.red.shade700,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        trailing: const Icon(Icons.edit_outlined, size: 18),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
