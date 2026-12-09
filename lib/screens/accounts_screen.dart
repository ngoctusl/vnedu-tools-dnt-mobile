import 'package:flutter/material.dart';
import '../main.dart';
import '../app_version.dart';
import '../models/account_model.dart';
import '../services/account_vault_service.dart';
import '../services/lesson_alarm_service.dart';

class AccountsScreen extends StatefulWidget {
  final AccountVaultService vault;
  final List<VnEduAccount> accounts;
  final AppAuthSettings settings;
  final LessonBellSettings bellSettings;
  final void Function(List<VnEduAccount>, AppAuthSettings) onDataChanged;
  final Future<void> Function(LessonBellSettings next) onBellSettingsChanged;
  final Future<void> Function(bool clearCookies) onLoginNow;

  const AccountsScreen({
    super.key,
    required this.vault,
    required this.accounts,
    required this.settings,
    required this.bellSettings,
    required this.onDataChanged,
    required this.onBellSettingsChanged,
    required this.onLoginNow,
  });

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  late TextEditingController _ssoCtrl;

  @override
  void initState() {
    super.initState();
    _ssoCtrl = TextEditingController(text: widget.settings.ssoUrl);
  }

  @override
  void dispose() {
    _ssoCtrl.dispose();
    super.dispose();
  }

  Future<void> _updateSettings(AppAuthSettings next) async {
    await widget.vault.saveSettings(next);
    widget.onDataChanged(widget.accounts, next);
  }

  Future<void> _pickSessionStartTime({required bool isMorning}) async {
    final currentStr = isMorning
        ? widget.bellSettings.morningStart
        : widget.bellSettings.afternoonStart;
    final initial = LessonBellSettings.parseTimeOfDay(
      currentStr,
      isMorning
          ? const TimeOfDay(hour: 7, minute: 0)
          : const TimeOfDay(hour: 13, minute: 30),
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: isMorning
          ? 'Chọn giờ vào Tiết 1 Buổi Sáng'
          : 'Chọn giờ vào Tiết 1 Buổi Chiều',
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    final next = isMorning
        ? widget.bellSettings.copyWith(morningStart: formatted)
        : widget.bellSettings.copyWith(afternoonStart: formatted);
    await widget.onBellSettingsChanged(next);
  }

  Future<void> _showAccountEditor({VnEduAccount? existing}) async {
    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    final userCtrl = TextEditingController(text: existing?.username ?? '');
    final passCtrl = TextEditingController(text: existing?.password ?? '');
    bool obscure = true;
    bool isDefault = existing?.isDefault ?? widget.accounts.isEmpty;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Thêm tài khoản vnEdu' : 'Sửa tài khoản vnEdu'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên gợi nhớ (VD: Thầy Tú - THCS)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: userCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Tên đăng nhập / SĐT / Email',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Mật khẩu vnEdu',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setDialogState(() => obscure = !obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  value: isDefault,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Đặt làm tài khoản đăng nhập mặc định'),
                  onChanged: (v) => setDialogState(() => isDefault = v ?? true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () {
                if (userCtrl.text.trim().isEmpty || passCtrl.text.isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Lưu bảo mật'),
            ),
          ],
        ),
      ),
    );

    if (saved == true) {
      final acc = VnEduAccount(
        id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
        label: labelCtrl.text.trim(),
        username: userCtrl.text.trim(),
        password: passCtrl.text,
        isDefault: isDefault,
      );
      final updated = await widget.vault.upsertAccount(acc);
      widget.onDataChanged(updated, widget.settings);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'Tài khoản vnEdu đã lưu',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            FilledButton.icon(
              onPressed: () => _showAccountEditor(),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Thêm'),
            ),
          ],
        ),
        const SizedBox(height: 8),

        if (widget.accounts.isEmpty)
          Card(
            elevation: 0,
            color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
            child: const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Chưa có tài khoản nào. Bấm "Thêm" để lưu tài khoản vnEdu (mã hóa bằng Android Keystore / iOS Keychain) giúp tự động đăng nhập.',
              ),
            ),
          )
        else
          ...widget.accounts.map((acc) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: Icon(
                    acc.isDefault
                        ? Icons.verified_user_rounded
                        : Icons.account_circle_outlined,
                    color: acc.isDefault ? cs.primary : Colors.grey,
                  ),
                  title: Text(
                    acc.label.isNotEmpty ? acc.label : acc.username,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    '${acc.username}${acc.isDefault ? "  •  Mặc định" : ""}',
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'use') {
                        final updated =
                            await widget.vault.setDefaultAccount(acc.id);
                        widget.onDataChanged(updated, widget.settings);
                        await widget.onLoginNow(true);
                      } else if (v == 'edit') {
                        await _showAccountEditor(existing: acc);
                      } else if (v == 'delete') {
                        final updated = await widget.vault.deleteAccount(acc.id);
                        widget.onDataChanged(updated, widget.settings);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'use',
                          child: Text('🔑 Đăng nhập tài khoản này')),
                      PopupMenuItem(value: 'edit', child: Text('✏️ Chỉnh sửa')),
                      PopupMenuItem(value: 'delete', child: Text('🗑️ Xóa')),
                    ],
                  ),
                  onTap: () async {
                    final updated =
                        await widget.vault.setDefaultAccount(acc.id);
                    widget.onDataChanged(updated, widget.settings);
                    await widget.onLoginNow(true);
                  },
                ),
              )),

        const SizedBox(height: 16),
        const Text(
          'Cấu hình đăng nhập & Hiển thị',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),

        SwitchListTile(
          value: widget.settings.autoLogin,
          title: const Text('Tự động điền & đăng nhập SSO'),
          subtitle: const Text(
              'Tự điền tài khoản mặc định tại trang user.vnedu.vn/sso'),
          onChanged: (v) =>
              _updateSettings(widget.settings.copyWith(autoLogin: v)),
        ),

        const SizedBox(height: 8),
        const Text(
          'Giao diện ứng dụng (Sáng / Tối)',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            segments: const [
              ButtonSegment<String>(
                value: 'system',
                icon: Icon(Icons.brightness_auto_rounded, size: 17),
                label: Text('Theo máy'),
              ),
              ButtonSegment<String>(
                value: 'light',
                icon: Icon(Icons.light_mode_rounded, size: 17),
                label: Text('Sáng'),
              ),
              ButtonSegment<String>(
                value: 'dark',
                icon: Icon(Icons.dark_mode_rounded, size: 17),
                label: Text('Tối'),
              ),
            ],
            selected: {widget.settings.themeMode},
            onSelectionChanged: (sel) async {
              final mode = sel.first;
              appThemeModeNotifier.value = parseAppThemeMode(mode);
              await _updateSettings(widget.settings.copyWith(themeMode: mode));
            },
          ),
        ),

        const SizedBox(height: 18),
        const Text(
          'Báo thức & Khung giờ tiết học',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: widget.bellSettings.enabled,
                  title: const Text(
                    'Bật báo thức nhắc tiết dạy',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5),
                  ),
                  subtitle: const Text(
                    'Tự tính giờ từng tiết trên TKB và nhắc trước khi vào lớp',
                    style: TextStyle(fontSize: 12),
                  ),
                  onChanged: (v) async {
                    if (v) {
                      await LessonAlarmService.instance.requestPermissions();
                    }
                    await widget.onBellSettingsChanged(
                      widget.bellSettings.copyWith(enabled: v),
                    );
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _pickSessionStartTime(isMorning: true),
                        icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                        label: Text(
                            'Tiết 1 Sáng: ${widget.bellSettings.morningStart}'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () =>
                            _pickSessionStartTime(isMorning: false),
                        icon: const Icon(Icons.wb_twilight_rounded, size: 18),
                        label: Text(
                            'Tiết 1 Chiều: ${widget.bellSettings.afternoonStart}'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: widget.bellSettings.periodMinutes,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Mỗi tiết (phút)',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                        ),
                        items: const [35, 40, 45, 50]
                            .map((m) => DropdownMenuItem(
                                value: m, child: Text('$m phút')))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            widget.onBellSettingsChanged(
                              widget.bellSettings.copyWith(periodMinutes: v),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: widget.bellSettings.shortBreakMinutes,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Nghỉ giữa tiết',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                        ),
                        items: const [0, 5, 10]
                            .map((m) => DropdownMenuItem(
                                value: m, child: Text('$m phút')))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            widget.onBellSettingsChanged(
                              widget.bellSettings
                                  .copyWith(shortBreakMinutes: v),
                            );
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: widget.bellSettings.longBreakMinutes,
                        isDense: true,
                        decoration: const InputDecoration(
                          labelText: 'Ra chơi (sau T2)',
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 10),
                        ),
                        items: const [10, 15, 20, 25]
                            .map((m) => DropdownMenuItem(
                                value: m, child: Text('$m phút')))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            widget.onBellSettingsChanged(
                              widget.bellSettings.copyWith(longBreakMinutes: v),
                            );
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Khung giờ tự tính:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Sáng: ${List.generate(5, (i) => 'T${i + 1} (${widget.bellSettings.computePeriodTime('1', i + 1).startLabel})').join(' • ')}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Chiều: ${List.generate(5, (i) => 'T${i + 1} (${widget.bellSettings.computePeriodTime('2', i + 1).startLabel})').join(' • ')}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: widget.bellSettings.onlyFirstAndGapped,
                  title: const Text(
                    'Chỉ báo tiết đầu buổi & tiết giãn cách',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Ví dụ: dạy T1, trống T2, dạy T3 → báo T1 & T3; dạy liền T1-T2 chỉ báo T1',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (v) => widget.onBellSettingsChanged(
                    widget.bellSettings.copyWith(onlyFirstAndGapped: v),
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Báo trước giờ vào lớp:',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [0, 5, 10, 15].map((m) {
                    final sel = widget.bellSettings.leadMinutes == m;
                    return ChoiceChip(
                      selected: sel,
                      showCheckmark: false,
                      label: Text(m == 0 ? 'Đúng giờ' : 'Trước $m phút'),
                      onSelected: (_) => widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(leadMinutes: m),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: widget.bellSettings.alertMode,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Cách báo thức',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'sound_vibrate_tts',
                      child: Text('Chuông + Rung + Giọng nói tiếng Việt'),
                    ),
                    DropdownMenuItem(
                      value: 'sound_vibrate',
                      child: Text('Chuông + Rung (Không đọc giọng nói)'),
                    ),
                    DropdownMenuItem(
                      value: 'vibrate_only',
                      child: Text('Chỉ Rung (Im lặng)'),
                    ),
                    DropdownMenuItem(
                      value: 'tts_only',
                      child: Text('Chỉ đọc giọng nói tiếng Việt'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(alertMode: v),
                      );
                    }
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: widget.bellSettings.ringtoneStyle,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Kiểu chuông báo',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'alarm',
                      child: Text('Chuông báo thức (Âm lượng lớn)'),
                    ),
                    DropdownMenuItem(
                      value: 'notification',
                      child: Text('Chuông thông báo (Nhẹ nhàng)'),
                    ),
                    DropdownMenuItem(
                      value: 'silent',
                      child: Text('Không phát chuông'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(ringtoneStyle: v),
                      );
                    }
                  },
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: widget.bellSettings.speakVietnamese,
                  title: const Text(
                    'Đọc nhắc nhở tiếng Việt',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    '"Chuẩn bị vào tiết ..., môn ..., tại lớp ..."',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  onChanged: (v) => widget.onBellSettingsChanged(
                    widget.bellSettings.copyWith(speakVietnamese: v),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => LessonAlarmService.instance
                            .speakSample(widget.bellSettings),
                        icon: const Icon(Icons.volume_up_rounded, size: 18),
                        label: const Text('Nghe thử giọng nói'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () async {
                          await LessonAlarmService.instance
                              .testAlarmIn5Seconds(widget.bellSettings);
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content:
                                    Text('Sẽ đổ chuông thử sau 5 giây nữa!'),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.alarm_on_rounded, size: 18),
                        label: const Text('Test báo thức (5s)'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 12),
        TextField(
          controller: _ssoCtrl,
          decoration: const InputDecoration(
            labelText: 'Link đăng nhập SSO vnEdu',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () async {
                  final next = widget.settings.copyWith(
                    ssoUrl: _ssoCtrl.text.trim().isEmpty
                        ? AppAuthSettings.defaultSsoUrl
                        : _ssoCtrl.text.trim(),
                  );
                  await _updateSettings(next);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Đã lưu cấu hình đường dẫn')),
                    );
                  }
                },
                icon: const Icon(Icons.save_outlined),
                label: const Text('Lưu cấu hình'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => widget.onLoginNow(true),
                icon: const Icon(Icons.login_rounded),
                label: const Text('Đăng nhập ngay'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Center(
          child: Text(
            'VnEdu Tools - DNT Mobile • Phiên bản v$kAppVersion',
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
