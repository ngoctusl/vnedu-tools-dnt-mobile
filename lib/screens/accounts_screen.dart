import 'package:flutter/material.dart';
import '../main.dart';
import '../app_version.dart';
import '../models/account_model.dart';
import '../services/account_vault_service.dart';

class AccountsScreen extends StatefulWidget {
  final AccountVaultService vault;
  final List<VnEduAccount> accounts;
  final AppAuthSettings settings;
  final void Function(List<VnEduAccount>, AppAuthSettings) onDataChanged;
  final Future<void> Function(bool clearCookies) onLoginNow;

  const AccountsScreen({
    super.key,
    required this.vault,
    required this.accounts,
    required this.settings,
    required this.onDataChanged,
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
        SwitchListTile(
          value: widget.settings.desktopMode,
          title: const Text('Chế độ giao diện Máy tính cho vnEdu'),
          subtitle: const Text(
              'Khuyên bật để hiển thị đầy đủ Sổ đầu bài, LBG, Ký số SmartCA'),
          onChanged: (v) =>
              _updateSettings(widget.settings.copyWith(desktopMode: v)),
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
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ),
      ],
    );
  }
}
