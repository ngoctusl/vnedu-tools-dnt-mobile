import 'package:flutter/material.dart';
import '../services/offline_cache_service.dart';

class KhdhLbgScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final Future<void> Function(String uniqueKey, LocalLbgEdit edit)
      onSaveLocalEdit;
  final Future<void> Function() onOpenLbgOnWeb;
  final Future<void> Function() onSyncLbgFromWeb;

  const KhdhLbgScreen({
    super.key,
    required this.data,
    required this.onSaveLocalEdit,
    required this.onOpenLbgOnWeb,
    required this.onSyncLbgFromWeb,
  });

  @override
  State<KhdhLbgScreen> createState() => _KhdhLbgScreenState();
}

class _KhdhLbgScreenState extends State<KhdhLbgScreen> {
  String _selectedWeek = 'ALL';
  String _selectedClass = 'ALL';
  bool _onlyIssues = false;

  Future<void> _openEditLessonSheet(LessonEntry lesson) async {
    final ppctCtrl = TextEditingController(text: lesson.ppctRaw);
    final tenBaiCtrl = TextEditingController(text: lesson.tenBai);
    final ghiChuCtrl = TextEditingController(text: lesson.ghiChu);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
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
              Text(
                'Sửa Lịch báo giảng • ${lesson.mon} (${lesson.lop})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Tuần ${lesson.weekKey.replaceAll(RegExp(r'\D'), '')} • Thứ ${lesson.thuNum} (${lesson.ngayFull}) • Tiết ${lesson.tietTkb}',
                style: TextStyle(fontSize: 12.5, color: Colors.grey.shade700),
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
                    style: TextStyle(color: Colors.red.shade800, fontSize: 12),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: ppctCtrl,
                decoration: const InputDecoration(
                  labelText: 'Tiết PPCT',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: tenBaiCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Tên bài dạy / Nội dung',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ghiChuCtrl,
                decoration: const InputDecoration(
                  labelText: 'Ghi chú',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await widget.onOpenLbgOnWeb();
                      },
                      icon: const Icon(Icons.open_in_browser_rounded),
                      label: const Text('Sửa trên vnEdu'),
                    ),
                  ),
                  const SizedBox(width: 10),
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
                      label: const Text('Lưu ghi chú sửa'),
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

    final classes = widget.data.lessons
        .map((l) => l.lop)
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final filtered = widget.data.lessons.where((l) {
      if (_selectedWeek != 'ALL' && l.weekKey != _selectedWeek) return false;
      if (_selectedClass != 'ALL' && l.lop != _selectedClass) return false;
      if (_onlyIssues && !l.hasPpctIssue) return false;
      return true;
    }).toList();

    return Column(
      children: [
        // Top action & filter bar
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: widget.onOpenLbgOnWeb,
                      icon: const Icon(Icons.edit_calendar_rounded, size: 18),
                      label: const Text('Mở trang sửa LBG trên vnEdu'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Tải lại KHDH từ LBG vnEdu',
                    onPressed: widget.onSyncLbgFromWeb,
                    icon: const Icon(Icons.sync_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _selectedWeek == 'ALL' || weeks.contains(_selectedWeek)
                          ? _selectedWeek
                          : 'ALL',
                      isDense: true,
                      decoration: const InputDecoration(
                        labelText: 'Tuần',
                        border: OutlineInputBorder(),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                      decoration: const InputDecoration(
                        labelText: 'Lớp',
                        border: OutlineInputBorder(),
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  FilterChip(
                    selected: _onlyIssues,
                    label: Text(
                        'Chỉ hiện lỗi PPCT (${widget.data.ppctIssueCount})'),
                    onSelected: (v) => setState(() => _onlyIssues = v),
                  ),
                  const Spacer(),
                  Text(
                    '${filtered.length} tiết',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade700,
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
                          ? 'Chưa có dữ liệu KHDH / LBG offline.\nHãy bấm nút Đồng bộ hoặc vào tab vnEdu Web.'
                          : 'Không có tiết học nào khớp bộ lọc.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade600),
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
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: l.hasPpctIssue
                              ? Colors.red.shade300
                              : (isEdited
                                  ? Colors.blue.shade300
                                  : Colors.grey.shade300),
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
                                    : cs.primaryContainer.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'PPCT: ${l.ppctRaw.isNotEmpty ? l.ppctRaw : "?"}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: l.hasPpctIssue
                                      ? Colors.red.shade800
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
                                  '✏️ Đã sửa nháp trên máy',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.blue.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              if (l.hasPpctIssue)
                                Text(
                                  '⚠️ ${l.ppctIssueMessage ?? "Nhảy tiết PPCT"}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.red.shade700,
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
