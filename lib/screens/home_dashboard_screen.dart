import 'package:flutter/material.dart';
import '../models/account_model.dart';
import '../services/offline_cache_service.dart';

class HomeDashboardScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final VnEduAccount? activeAccount;
  final bool isSyncing;
  final Future<void> Function() onSyncOfflineData;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> payload)
      onSignSingleLesson;
  final Future<void> Function(String lop, String tuan) onOpenSdbClassPage;
  final VoidCallback onOpenKhdhIssues;
  final VoidCallback onOpenAccounts;
  final VoidCallback onOpenVnEduWeb;

  const HomeDashboardScreen({
    super.key,
    required this.data,
    required this.activeAccount,
    required this.isSyncing,
    required this.onSyncOfflineData,
    required this.onSignSingleLesson,
    required this.onOpenSdbClassPage,
    required this.onOpenKhdhIssues,
    required this.onOpenAccounts,
    required this.onOpenVnEduWeb,
  });

  @override
  State<HomeDashboardScreen> createState() => _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends State<HomeDashboardScreen> {
  String _selectedWeek = '';
  late int _selectedThu; // 2..7

  @override
  void initState() {
    super.initState();
    final wd = DateTime.now().weekday; // 1=Mon..7=Sun
    _selectedThu = (wd >= 1 && wd <= 6) ? wd + 1 : 2;
    _syncDefaultWeek();
  }

  @override
  void didUpdateWidget(covariant HomeDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_selectedWeek.isEmpty ||
        !_availableWeeks.contains(_selectedWeek)) {
      _syncDefaultWeek();
    }
  }

  List<String> get _availableWeeks {
    final set = <String>{};
    for (final l in widget.data.lessons) {
      if (l.weekKey.isNotEmpty) set.add(l.weekKey);
    }
    final list = set.toList()
      ..sort((a, b) {
        final na = int.tryParse(a.replaceAll(RegExp(r'\D'), '')) ?? 0;
        final nb = int.tryParse(b.replaceAll(RegExp(r'\D'), '')) ?? 0;
        return na.compareTo(nb);
      });
    return list;
  }

  void _syncDefaultWeek() {
    final weeks = _availableWeeks;
    if (weeks.isEmpty) {
      _selectedWeek = '';
      return;
    }
    // Try matching today's date (dd/MM or dd/MM/yyyy)
    final now = DateTime.now();
    final ddMm =
        '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}';
    for (final l in widget.data.lessons) {
      if (l.ngayFull.contains(ddMm) || l.ngay.contains(ddMm)) {
        _selectedWeek = l.weekKey;
        return;
      }
    }
    // Fallback to latest week with unsigned alerts or last week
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

  bool _isUnsignedLesson(LessonEntry l) {
    final wNum = int.tryParse(l.weekKey.replaceAll(RegExp(r'\D'), '')) ?? -1;
    final lLop = l.lop.trim().toUpperCase();
    final lMon = OfflineCacheService.normalizeVn(l.mon);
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
      if (lMon == aMon || lMon.contains(aMon) || aMon.contains(lMon)) {
        return true;
      }
    }
    return false;
  }

  Future<void> _openSignSheet(LessonEntry lesson) async {
    final nhanXetCtrl = TextEditingController(
      text: widget.data.reviewPresets.isNotEmpty
          ? widget.data.reviewPresets.first
          : 'Học sinh tích cực, hiểu bài.',
    );
    final tenBaiCtrl = TextEditingController(text: lesson.tenBai);
    final ppctCtrl = TextEditingController(text: lesson.ppctRaw);
    final diemCtrl = TextEditingController();
    final ktmCtrl = TextEditingController();
    final nghiCtrl = TextEditingController(text: '0');
    String xepLoai = '1';
    bool submitting = false;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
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
                        color: Colors.grey.shade300,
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
                          lesson.lop.isNotEmpty ? lesson.lop : 'T${lesson.tietTkb}',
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
                              'Ký Sổ đầu bài • ${lesson.mon}',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Lớp ${lesson.lop} • ${lesson.buoiLabel} Tiết ${lesson.tietTkb} • Thứ ${lesson.thuNum} (${lesson.ngayFull})',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Colors.grey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: tenBaiCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Tên bài dạy',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: ppctCtrl,
                          decoration: const InputDecoration(
                            labelText: 'PPCT',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ),
                    ],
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
                    children: widget.data.reviewPresets
                        .take(5)
                        .map(
                          (preset) => ActionChip(
                            label: Text(
                              preset,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onPressed: () {
                              nhanXetCtrl.text = preset;
                            },
                          ),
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
                            DropdownMenuItem(value: '3', child: Text('Trung bình')),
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
                          label: const Text('Mở trang SĐB'),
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
                                  });
                                  setSheetState(() => submitting = false);
                                  if (!ctx.mounted) return;
                                  if (res['ok'] == true) {
                                    Navigator.pop(ctx);
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          (res['message'] ?? 'Đã ký SĐB thành công!')
                                              .toString(),
                                        ),
                                      ),
                                    );
                                  } else {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          (res['error'] ??
                                                  'Không thể ký trực tiếp, hãy bấm Mở trang SĐB')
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
                              submitting ? 'Đang ký...' : 'Ký SĐB tiết này'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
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

    return RefreshIndicator(
      onRefresh: widget.onSyncOfflineData,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          // 1. Teacher & Offline Sync Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [cs.primary, cs.primary.withValues(alpha: 0.82)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const CircleAvatar(
                      radius: 20,
                      backgroundColor: Colors.white24,
                      child: Icon(Icons.school_rounded, color: Colors.white),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.data.teacherName.isNotEmpty
                                ? widget.data.teacherName
                                : (widget.activeAccount?.label.isNotEmpty == true
                                    ? widget.activeAccount!.label
                                    : 'Giáo viên vnEdu'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            widget.data.lastSyncedAt.isNotEmpty
                                ? 'Đã lưu offline • Đồng bộ lúc ${widget.data.lastSyncedAt}'
                                : 'Chưa đồng bộ dữ liệu offline về máy',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: cs.primary,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                      onPressed:
                          widget.isSyncing ? null : widget.onSyncOfflineData,
                      icon: widget.isSyncing
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.sync_rounded, size: 18),
                      label: Text(widget.isSyncing ? 'Đang tải' : 'Đồng bộ'),
                    ),
                  ],
                ),
                if (widget.data.lessons.isEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline,
                            color: Colors.amberAccent, size: 18),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Đăng nhập vnEdu ở tab "vnEdu Web" rồi bấm "Đồng bộ" để xem TKB và danh sách học sinh ngoại tuyến.',
                            style:
                                TextStyle(color: Colors.white, fontSize: 12),
                          ),
                        ),
                        TextButton(
                          onPressed: widget.onOpenVnEduWeb,
                          style: TextButton.styleFrom(
                              foregroundColor: Colors.amberAccent),
                          child: const Text('Mở web'),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 12),

          // 2. Alerts & Notifications section
          if (widget.activeAccount == null ||
              widget.data.unsignedAlerts.isNotEmpty ||
              widget.data.ppctIssueCount > 0) ...[
            const Text(
              'Thông báo & Cảnh báo',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            if (widget.activeAccount == null)
              _AlertBannerCard(
                icon: Icons.key_rounded,
                color: Colors.blue,
                title: 'Chưa lưu tài khoản vnEdu',
                subtitle: 'Lưu tài khoản để tự động đăng nhập SSO & vào Giáo viên',
                actionLabel: 'Cài đặt',
                onTap: widget.onOpenAccounts,
              ),
            if (widget.data.unsignedAlerts.isNotEmpty)
              _AlertBannerCard(
                icon: Icons.warning_amber_rounded,
                color: Colors.orange.shade800,
                title:
                    'Có ${widget.data.unsignedAlerts.length} lượt chưa ký Sổ đầu bài',
                subtitle: widget.data.unsignedAlerts
                    .take(3)
                    .map((a) => 'T${a.tuan} ${a.lop} (${a.mon})')
                    .join(' • '),
                actionLabel: 'Xem',
                onTap: () {
                  final first = widget.data.unsignedAlerts.first;
                  setState(() {
                    final match = weeks.where((k) =>
                        k.replaceAll(RegExp(r'\D'), '') ==
                        first.tuan.toString());
                    if (match.isNotEmpty) _selectedWeek = match.first;
                    if (first.thuNum >= 2 && first.thuNum <= 7) {
                      _selectedThu = first.thuNum;
                    }
                  });
                },
              ),
            if (widget.data.ppctIssueCount > 0)
              _AlertBannerCard(
                icon: Icons.rule_folder_rounded,
                color: Colors.red.shade700,
                title:
                    'Phát hiện ${widget.data.ppctIssueCount} dòng nghi ngờ nhảy tiết PPCT',
                subtitle: 'Chạm để mở Kế hoạch dạy học kiểm tra và chỉnh sửa',
                actionLabel: 'Kiểm tra',
                onTap: widget.onOpenKhdhIssues,
              ),
            const SizedBox(height: 8),
          ],

          // 3. Daily Timetable Header & Week Selector
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Thời khóa biểu hàng ngày',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
              if (weeks.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(20),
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
                              child: Text('Tuần ${w.replaceAll(RegExp(r'\D'), '')}'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _selectedWeek = v);
                      },
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Day of week selector pills (T2 -> T7)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [2, 3, 4, 5, 6, 7].map((thu) {
                final isSelected = _selectedThu == thu;
                final isToday = DateTime.now().weekday + 1 == thu;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: isSelected,
                    label: Text(isToday ? 'Thứ $thu (Nay)' : 'Thứ $thu'),
                    onSelected: (_) => setState(() => _selectedThu = thu),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 10),

          if (dayLessons.isEmpty)
            Card(
              elevation: 0,
              color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Icon(Icons.event_available_rounded,
                        size: 36, color: Colors.grey.shade500),
                    const SizedBox(height: 8),
                    Text(
                      widget.data.lessons.isEmpty
                          ? 'Chưa có dữ liệu Thời khóa biểu offline.'
                          : 'Không có tiết dạy nào vào Thứ $_selectedThu.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            if (morning.isNotEmpty) ...[
              _SessionHeader(
                  title: 'Buổi Sáng', icon: Icons.wb_sunny_outlined),
              ...morning.map((l) => _LessonCard(
                    lesson: l,
                    isUnsigned: _isUnsignedLesson(l),
                    onTap: () => _openSignSheet(l),
                  )),
            ],
            if (afternoon.isNotEmpty) ...[
              const SizedBox(height: 8),
              _SessionHeader(
                  title: 'Buổi Chiều', icon: Icons.wb_twilight_rounded),
              ...afternoon.map((l) => _LessonCard(
                    lesson: l,
                    isUnsigned: _isUnsignedLesson(l),
                    onTap: () => _openSignSheet(l),
                  )),
            ],
          ],
        ],
      ),
    );
  }
}

class _AlertBannerCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onTap;

  const _AlertBannerCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 6),
      color: color.withValues(alpha: 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.25)),
      ),
      child: ListTile(
        dense: true,
        leading: Icon(icon, color: color),
        title: Text(
          title,
          style: TextStyle(
              fontWeight: FontWeight.w700, fontSize: 13, color: color),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: TextButton(
          onPressed: onTap,
          child: Text(actionLabel),
        ),
        onTap: onTap,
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 2),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.blueGrey),
          const SizedBox(width: 6),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Colors.blueGrey,
            ),
          ),
        ],
      ),
    );
  }
}

class _LessonCard extends StatelessWidget {
  final LessonEntry lesson;
  final bool isUnsigned;
  final VoidCallback onTap;

  const _LessonCard({
    required this.lesson,
    required this.isUnsigned,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final badgeColor = isUnsigned ? Colors.orange.shade800 : Colors.teal;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isUnsigned
              ? Colors.orange.withValues(alpha: 0.45)
              : Colors.grey.shade300,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Container(
                width: 50,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: cs.primaryContainer.withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      'Tiết ${lesson.tietTkb}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: cs.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      lesson.lop,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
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
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: badgeColor.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            isUnsigned ? 'Chưa ký SĐB' : 'Chạm để ký',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: badgeColor,
                            ),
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
                        fontSize: 12.5,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'PPCT: ${lesson.ppctRaw.isNotEmpty ? lesson.ppctRaw : "—"}  •  ${lesson.ngayFull}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
