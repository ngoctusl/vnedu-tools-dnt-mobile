import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/background_permission_service.dart';
import '../services/daily_reminder_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/offline_cache_service.dart';

class DailyReminderScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final LessonBellSettings bellSettings;
  final ValueChanged<DailyReminderSettings>? onSettingsChanged;

  const DailyReminderScreen({
    super.key,
    required this.data,
    required this.bellSettings,
    this.onSettingsChanged,
  });

  @override
  State<DailyReminderScreen> createState() => _DailyReminderScreenState();
}

class _DailyReminderScreenState extends State<DailyReminderScreen>
    with WidgetsBindingObserver {
  DailyReminderSettings _settings = const DailyReminderSettings();
  BackgroundPermissionStatus _permStatus = const BackgroundPermissionStatus();
  bool _loading = true;
  bool _saving = false;
  int _scheduledCount = 0;
  final TextEditingController _repeatIntervalCtrl =
      TextEditingController(text: '3');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    _repeatIntervalCtrl.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _syncRepeatIntervalText(int minutes) {
    final s = minutes.toString();
    if (_repeatIntervalCtrl.text != s) {
      _repeatIntervalCtrl.text = s;
      _repeatIntervalCtrl.selection = TextSelection.collapsed(offset: s.length);
    }
  }

  void _applyCustomRepeatInterval() {
    final raw = int.tryParse(_repeatIntervalCtrl.text.trim());
    if (raw == null || raw < 1) {
      _syncRepeatIntervalText(_settings.repeatIntervalMinutes);
      return;
    }
    final clamped = raw.clamp(1, 60);
    _syncRepeatIntervalText(clamped);
    if (clamped != _settings.repeatIntervalMinutes) {
      _update(
        _settings.copyWith(repeatIntervalMinutes: clamped),
        toast: 'Đã đặt khoảng lặp lại mỗi $clamped phút',
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshPermissions();
    }
  }

  Future<void> _refreshPermissions() async {
    final st = await BackgroundPermissionService.instance.checkStatus();
    if (!mounted) return;
    setState(() => _permStatus = st);
  }

  Future<void> _load() async {
    try {
      final s = await DailyReminderService.instance.loadSettings();
      final perm = await BackgroundPermissionService.instance.checkStatus();
      if (!mounted) return;
      final upcoming = DailyReminderService.instance.computeUpcomingReminders(
        settings: s,
        bellSettings: widget.bellSettings,
        data: widget.data,
      );
      _syncRepeatIntervalText(s.repeatIntervalMinutes);
      setState(() {
        _settings = s;
        _permStatus = perm;
        _scheduledCount = s.enabled ? upcoming.length : 0;
        _loading = false;
      });
    } catch (_) {
      // Đảm bảo không treo trạng thái tải nếu dữ liệu nhắc nhở cục bộ lỗi
    } finally {
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _update(DailyReminderSettings next, {String? toast}) async {
    setState(() {
      _settings = next;
      _saving = true;
    });
    await DailyReminderService.instance.saveSettings(next);
    final cnt = await DailyReminderService.instance.rescheduleAll(
      settings: next,
      bellSettings: widget.bellSettings,
      data: widget.data,
    );
    widget.onSettingsChanged?.call(next);
    if (!mounted) return;
    setState(() {
      _scheduledCount = cnt;
      _saving = false;
    });
    if (toast != null && toast.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(toast), duration: const Duration(seconds: 2)),
      );
    }
  }

  Future<void> _pickTime({
    required String currentHm,
    required ValueChanged<String> onPicked,
  }) async {
    final mins = LessonBellSettings.parseHmToMinutes(currentHm, 6 * 60 + 30);
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: mins ~/ 60, minute: mins % 60),
    );
    if (picked == null) return;
    final hm =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    onPicked(hm);
  }

  Future<void> _openAddCustomDialog() => _openCustomReminderDialog();

  Future<void> _openCustomReminderDialog({
    CustomDailyReminder? editing,
    int? index,
  }) async {
    final isEdit = editing != null && index != null;
    final titleCtrl = TextEditingController(text: editing?.title ?? '');
    String timeHm = editing?.timeHm ?? '06:45';
    final selectedDays = editing != null && editing.weekdays.isNotEmpty
        ? Set<int>.from(editing.weekdays)
        : <int>{1, 2, 3, 4, 5, 6};

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(isEdit
              ? 'Chỉnh sửa nhắc việc cá nhân'
              : 'Thêm nhắc việc hàng ngày'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nội dung nhắc nhở',
                    hintText: 'VD: Kiểm tra giáo án & sổ đầu bài',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Giờ nhắc:',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(width: 10),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final mins =
                            LessonBellSettings.parseHmToMinutes(timeHm, 405);
                        final p = await showTimePicker(
                          context: ctx,
                          initialTime:
                              TimeOfDay(hour: mins ~/ 60, minute: mins % 60),
                        );
                        if (p != null) {
                          setDlg(() {
                            timeHm =
                                '${p.hour.toString().padLeft(2, '0')}:${p.minute.toString().padLeft(2, '0')}';
                          });
                        }
                      },
                      icon: const Icon(Icons.access_time_rounded, size: 17),
                      label: Text(timeHm),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Lặp vào các thứ:',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final d in [1, 2, 3, 4, 5, 6, 7])
                      FilterChip(
                        label: Text(d == 7 ? 'CN' : 'T${d + 1}'),
                        selected: selectedDays.contains(d),
                        visualDensity: VisualDensity.compact,
                        onSelected: (sel) {
                          setDlg(() {
                            if (sel) {
                              selectedDays.add(d);
                            } else if (selectedDays.length > 1) {
                              selectedDays.remove(d);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Huỷ'),
            ),
            FilledButton(
              onPressed: () {
                if (titleCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: Text(isEdit ? 'Cập nhật' : 'Lưu nhắc'),
            ),
          ],
        ),
      ),
    );

    if (ok == true && titleCtrl.text.trim().isNotEmpty) {
      final cleanTitle = titleCtrl.text.trim();
      final sortedDays = selectedDays.toList()..sort();
      if (isEdit) {
        final updatedItem = editing.copyWith(
          title: cleanTitle,
          timeHm: timeHm,
          weekdays: sortedDays,
        );
        final updatedList =
            List<CustomDailyReminder>.from(_settings.customReminders);
        if (index >= 0 && index < updatedList.length) {
          updatedList[index] = updatedItem;
          await _update(
            _settings.copyWith(customReminders: updatedList),
            toast: 'Đã cập nhật nhắc việc "$cleanTitle" lúc $timeHm',
          );
        }
      } else {
        final item = CustomDailyReminder(
          id: 'cr_${DateTime.now().millisecondsSinceEpoch}',
          title: cleanTitle,
          timeHm: timeHm,
          weekdays: sortedDays,
          enabled: true,
        );
        final updatedList = [..._settings.customReminders, item];
        await _update(
          _settings.copyWith(customReminders: updatedList),
          toast: 'Đã thêm nhắc việc "${item.title}" lúc $timeHm',
        );
      }
    }
    titleCtrl.dispose();
  }

  String _formatWeekdayList(List<int> days) {
    if (days.length == 6 && !days.contains(7)) return 'Thứ 2 – Thứ 7';
    if (days.length == 7) return 'Cả tuần';
    return days.map((d) => d == 7 ? 'CN' : 'T${d + 1}').join(', ');
  }

  String _formatDateTime(DateTime dt) {
    const wdNames = {
      1: 'Thứ 2',
      2: 'Thứ 3',
      3: 'Thứ 4',
      4: 'Thứ 5',
      5: 'Thứ 6',
      6: 'Thứ 7',
      7: 'CN',
    };
    final wd = wdNames[dt.weekday] ?? '';
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mi = dt.minute.toString().padLeft(2, '0');
    return '$wd ($dd/$mm) • $hh:$mi';
  }

  Widget _buildCard({
    required bool isDark,
    required IconData icon,
    required Color accent,
    required String title,
    String? subtitle,
    Widget? trailing,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardTheme.color ?? Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: isDark ? 0.65 : 0.9),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: isDark ? 0.2 : 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, color: accent, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (subtitle != null && subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final upcoming = DailyReminderService.instance.computeUpcomingReminders(
      settings: _settings,
      bellSettings: widget.bellSettings,
      data: widget.data,
    );
    final detectedHr = widget.data.soKetLopName.trim();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
      children: [
        // 0. Master switch & quick test banner
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: isDark
                  ? const [Color(0xFF1E293B), Color(0xFF0F172A)]
                  : const [Color(0xFFEFF6FF), Color(0xFFF8FAFC)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: _settings.enabled
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFD97706)
                          .withValues(alpha: isDark ? 0.22 : 0.14),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: const Icon(
                      Icons.alarm_on_rounded,
                      color: Color(0xFFD97706),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Bật nhắc nhở hàng ngày',
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          _settings.enabled
                              ? 'Đang lên lịch $_scheduledCount mốc nhắc trong 7 ngày tới'
                              : 'Tự nhắc chuẩn bị đi trường & lên lớp chủ nhiệm',
                          style: TextStyle(
                            fontSize: 12.2,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: _settings.enabled,
                    onChanged: _saving
                        ? null
                        : (v) => _update(
                              _settings.copyWith(enabled: v),
                              toast: v
                                  ? 'Đã bật nhắc nhở hàng ngày!'
                                  : 'Đã tắt nhắc thông báo hàng ngày.',
                            ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await DailyReminderService.instance
                            .testReminderNow(_settings);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Đã đặt nhắc thông báo thử sau 5 giây — màn hình nhắc sẽ bật lên, bấm "Đã nhận" để tắt nhắc thông báo!',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.notifications_active_rounded,
                          size: 17),
                      label: const Text('Thử nhắc (5s)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await BackgroundPermissionService.instance
                          .ackAllActiveReminders();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('🔕 Đã tắt nhắc thông báo đang kêu.'),
                        ),
                      );
                    },
                    icon: const Icon(Icons.notifications_off_rounded, size: 17),
                    label: const Text('Tắt nhắc TB'),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (BackgroundPermissionService.instance.isAndroid &&
            (!_permStatus.notificationsGranted ||
                !_permStatus.canScheduleExactAlarms ||
                !_permStatus.canUseFullScreenIntent ||
                !_permStatus.canDrawOverlays ||
                !_permStatus.ignoringBatteryOptimizations))
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF2B1C10) : const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.shield_outlined, color: Color(0xFFD97706), size: 19),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Cấp quyền để bật màn hình nhắc thông báo',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Để màn hình "Đã nhận — Tắt nhắc thông báo" tự bật lên ngay cả khi khóa máy hoặc đang dùng ứng dụng khác, vui lòng bật các quyền còn thiếu bên dưới:',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF78350F),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (!_permStatus.canDrawOverlays)
                      FilledButton.tonal(
                        onPressed: () => BackgroundPermissionService.instance
                            .requestOverlayPermission(),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Bật Hiển thị trên ứng dụng khác'),
                      ),
                    if (!_permStatus.canUseFullScreenIntent)
                      FilledButton.tonal(
                        onPressed: () => BackgroundPermissionService.instance
                            .requestFullScreenIntentPermission(),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Bật Toàn màn hình khóa'),
                      ),
                    if (!_permStatus.canScheduleExactAlarms)
                      FilledButton.tonal(
                        onPressed: () => BackgroundPermissionService.instance
                            .requestExactAlarmPermission(),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Bật Báo thức đúng giờ'),
                      ),
                    if (!_permStatus.notificationsGranted)
                      FilledButton.tonal(
                        onPressed: () => BackgroundPermissionService.instance
                            .openAppNotificationSettings(),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Bật Thông báo'),
                      ),
                    if (!_permStatus.ignoringBatteryOptimizations)
                      FilledButton.tonal(
                        onPressed: () => BackgroundPermissionService.instance
                            .requestIgnoreBatteryOptimizations(),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Tắt Tiết kiệm pin'),
                      ),
                    if (_permStatus.manufacturer.toLowerCase().contains('xiaomi') ||
                        _permStatus.manufacturer.toLowerCase().contains('redmi') ||
                        _permStatus.manufacturer.toLowerCase().contains('poco'))
                      OutlinedButton(
                        onPressed: () => BackgroundPermissionService.instance
                            .openAppDetailsSettings(),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        child: const Text('Xiaomi: Quyền khác (Pop-up nền)'),
                      ),
                  ],
                ),
              ],
            ),
          ),

        // 1. Nhắc chuẩn bị đi trường theo TKB
        _buildCard(
          isDark: isDark,
          icon: Icons.directions_walk_rounded,
          accent: const Color(0xFF0068B7),
          title: 'Chuẩn bị đi trường theo TKB',
          subtitle: 'Tự đọc giờ vào tiết đầu buổi từ TKB/LBG đã đồng bộ',
          trailing: Switch(
            value: _settings.remindBeforeTeaching,
            onChanged: (v) =>
                _update(_settings.copyWith(remindBeforeTeaching: v)),
          ),
          child: Opacity(
            opacity: _settings.remindBeforeTeaching ? 1.0 : 0.45,
            child: IgnorePointer(
              ignoring: !_settings.remindBeforeTeaching,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Nhắc trước tiết đầu buổi:',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final mins in [15, 20, 30, 45, 60])
                        ChoiceChip(
                          label: Text('$mins phút'),
                          selected: _settings.teachLeadMinutes == mins,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _update(
                              _settings.copyWith(teachLeadMinutes: mins)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilterChip(
                        label: const Text('Buổi Sáng'),
                        selected: _settings.remindMorningSession,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => _update(
                            _settings.copyWith(remindMorningSession: v)),
                      ),
                      FilterChip(
                        label: const Text('Buổi Chiều'),
                        selected: _settings.remindAfternoonSession,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => _update(
                            _settings.copyWith(remindAfternoonSession: v)),
                      ),
                      FilterChip(
                        label: const Text('Chỉ tiết đầu buổi'),
                        selected: _settings.remindOnlyFirstPerSession,
                        visualDensity: VisualDensity.compact,
                        onSelected: (v) => _update(
                            _settings.copyWith(remindOnlyFirstPerSession: v)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // 2. Nhắc lên chủ nhiệm trông lớp / truy bài
        _buildCard(
          isDark: isDark,
          icon: Icons.groups_rounded,
          accent: const Color(0xFF059669),
          title: 'Lên chủ nhiệm trông lớp',
          subtitle: detectedHr.isNotEmpty
              ? 'Tự nhận lớp chủ nhiệm: $detectedHr'
              : 'Nhắc lên lớp truy bài, ổn định nền nếp đầu giờ',
          trailing: Switch(
            value: _settings.remindHomeroom,
            onChanged: (v) => _update(_settings.copyWith(remindHomeroom: v)),
          ),
          child: Opacity(
            opacity: _settings.remindHomeroom ? 1.0 : 0.45,
            child: IgnorePointer(
              ignoring: !_settings.remindHomeroom,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _settings.homeroomMorningEnabled,
                          title: const Text('Đầu giờ Sáng',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                          onChanged: (v) => _update(_settings.copyWith(
                              homeroomMorningEnabled: v == true)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: !_settings.homeroomMorningEnabled
                            ? null
                            : () => _pickTime(
                                  currentHm: _settings.homeroomMorningTime,
                                  onPicked: (hm) => _update(_settings.copyWith(
                                      homeroomMorningTime: hm)),
                                ),
                        icon: const Icon(Icons.access_time_rounded, size: 16),
                        label: Text(_settings.homeroomMorningTime),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _settings.homeroomAfternoonEnabled,
                          title: const Text('Đầu giờ Chiều',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600)),
                          onChanged: (v) => _update(_settings.copyWith(
                              homeroomAfternoonEnabled: v == true)),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: !_settings.homeroomAfternoonEnabled
                            ? null
                            : () => _pickTime(
                                  currentHm: _settings.homeroomAfternoonTime,
                                  onPicked: (hm) => _update(_settings.copyWith(
                                      homeroomAfternoonTime: hm)),
                                ),
                        icon: const Icon(Icons.access_time_rounded, size: 16),
                        label: Text(_settings.homeroomAfternoonTime),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Các ngày nhắc trong tuần:',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final d in [1, 2, 3, 4, 5, 6])
                        FilterChip(
                          label: Text('T${d + 1}'),
                          selected: _settings.homeroomWeekdays.contains(d),
                          visualDensity: VisualDensity.compact,
                          onSelected: (sel) {
                            final nextDays =
                                List<int>.from(_settings.homeroomWeekdays);
                            if (sel && !nextDays.contains(d)) {
                              nextDays.add(d);
                            } else if (!sel && nextDays.length > 1) {
                              nextDays.remove(d);
                            }
                            nextDays.sort();
                            _update(
                                _settings.copyWith(homeroomWeekdays: nextDays));
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // 3. Nhắc đi nhắc lại cho tới khi quá giờ hoặc giáo viên bấm Đã nhận
        _buildCard(
          isDark: isDark,
          icon: Icons.repeat_on_rounded,
          accent: const Color(0xFFF37021),
          title: 'Nhắc đi nhắc lại tới khi quá giờ',
          subtitle:
              'Tự động lặp lại cho tới khi quá giờ sự kiện hoặc khi bấm "Đã nhận"',
          trailing: Switch(
            value: _settings.repeatUntilAck,
            onChanged: (v) => _update(_settings.copyWith(repeatUntilAck: v)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_settings.repeatUntilAck) ...[
                const Text(
                  'Khoảng lặp lại nếu chưa bấm Đã nhận (phút):',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final m in [2, 3, 5, 10])
                      ChoiceChip(
                        label: Text('Mỗi $m phút'),
                        selected: _settings.repeatIntervalMinutes == m,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          _syncRepeatIntervalText(m);
                          _update(
                              _settings.copyWith(repeatIntervalMinutes: m));
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    SizedBox(
                      width: 112,
                      child: TextField(
                        controller: _repeatIntervalCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(2),
                        ],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                        decoration: InputDecoration(
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          suffixText: 'phút',
                          hintText: '1–60',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onSubmitted: (_) => _applyCustomRepeatInterval(),
                        onEditingComplete: () {
                          FocusScope.of(context).unfocus();
                          _applyCustomRepeatInterval();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () {
                        FocusScope.of(context).unfocus();
                        _applyCustomRepeatInterval();
                      },
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      child: const Text('Áp dụng'),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Lặp liên tục tới khi quá giờ',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              const Text(
                'Số lần nhắc mỗi mốc:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                'Mỗi lượt đến giờ sẽ đọc/báo đúng số lần đã chọn (chỉ rung trong lúc đang nhắc).',
                style: TextStyle(
                  fontSize: 11.5,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in [1, 2, 3, 5])
                    ChoiceChip(
                      label: Text('$c lần'),
                      selected: _settings.alertsPerMilestone == c,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          _update(_settings.copyWith(alertsPerMilestone: c)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                'Kiểu báo thức:',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final m in const [
                    ('sound_vibrate', '🔔 Chuông + Rung'),
                    ('tts_vibrate', '🗣️ Đọc giọng Việt + Rung'),
                    ('vibrate_only', '📳 Chỉ rung'),
                  ])
                    ChoiceChip(
                      label: Text(m.$2),
                      selected: _settings.alertMode == m.$1,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          _update(_settings.copyWith(alertMode: m.$1)),
                    ),
                ],
              ),
              if (_settings.alertMode != 'vibrate_only') ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Text('Âm lượng:',
                        style: TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                    Expanded(
                      child: Slider(
                        value: _settings.volumePercent.clamp(0, 500).toDouble(),
                        min: 0,
                        max: 500,
                        divisions: 50,
                        label: _settings.volumePercent == 0
                            ? 'Tắt tiếng'
                            : (_settings.volumePercent > 100
                                ? '${_settings.volumePercent}% (Boost)'
                                : '${_settings.volumePercent}%'),
                        onChanged: (v) => setState(() => _settings =
                            _settings.copyWith(volumePercent: v.round())),
                        onChangeEnd: (v) => _update(
                            _settings.copyWith(volumePercent: v.round())),
                      ),
                    ),
                    Text(
                      _settings.volumePercent == 0
                          ? '0%'
                          : '${_settings.volumePercent}%',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: _settings.volumePercent > 100
                            ? const Color(0xFFF37021)
                            : null,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // 4. Nhắc việc cá nhân tuỳ chỉnh
        _buildCard(
          isDark: isDark,
          icon: Icons.playlist_add_check_rounded,
          accent: const Color(0xFF7C3AED),
          title: 'Nhắc việc cá nhân hàng ngày',
          subtitle: 'Thêm mốc giờ riêng • Giữ lì vào mục để chỉnh sửa',
          trailing: TextButton.icon(
            onPressed: _openAddCustomDialog,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Thêm'),
          ),
          child: _settings.customReminders.isEmpty
              ? Text(
                  'Chưa có nhắc việc riêng. Bấm "+ Thêm" để tạo mốc nhắc tuỳ chỉnh.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                )
              : Column(
                  children: [
                    for (int i = 0; i < _settings.customReminders.length; i++)
                      Builder(builder: (_) {
                        final item = _settings.customReminders[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Material(
                            color: isDark
                                ? const Color(0xFF0F172A)
                                : const Color(0xFFF8FAFC),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onLongPress: () => _openCustomReminderDialog(
                                editing: item,
                                index: i,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6),
                                child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item.timeHm} • ${item.title}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      _formatWeekdayList(item.weekdays),
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: isDark
                                            ? const Color(0xFF94A3B8)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Switch(
                                value: item.enabled,
                                onChanged: (v) {
                                  final next = List<CustomDailyReminder>.from(
                                      _settings.customReminders);
                                  next[i] = item.copyWith(enabled: v);
                                  _update(
                                      _settings.copyWith(customReminders: next));
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline_rounded,
                                    size: 18, color: Colors.redAccent),
                                onPressed: () {
                                  final next = List<CustomDailyReminder>.from(
                                      _settings.customReminders)
                                    ..removeAt(i);
                                  _update(
                                      _settings.copyWith(customReminders: next));
                                },
                              ),
                            ],
                          ),
                              ),
                            ),
                          ),
                        );
                      }),
                  ],
                ),
        ),

        // 5. Lịch nhắc dự kiến 7 ngày tới
        _buildCard(
          isDark: isDark,
          icon: Icons.event_available_rounded,
          accent: cs.primary,
          title: 'Lịch nhắc dự kiến (${upcoming.length} mốc)',
          subtitle: _settings.enabled
              ? 'Tự động đồng bộ lại mỗi khi cập nhật TKB/LBG'
              : 'Bật công tắc phía trên để kích hoạt các mốc nhắc này',
          child: upcoming.isEmpty
              ? Text(
                  'Chưa có mốc nhắc nào trong 7 ngày tới. Hãy kiểm tra dữ liệu TKB hoặc bật mục nhắc ở trên.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                )
              : Column(
                  children: [
                    for (final item in upcoming.take(10))
                      Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0F172A)
                              : const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _formatDateTime(item.triggerAt),
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: cs.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              item.title,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              item.body,
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (upcoming.length > 10)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '... và ${upcoming.length - 10} mốc nhắc khác trong 7 ngày tới.',
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: isDark
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
