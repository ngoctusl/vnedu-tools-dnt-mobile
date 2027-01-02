import 'package:flutter/services.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import '../main.dart';
import '../services/app_shared_data_store.dart';
import '../services/vip_feature_gate.dart';
import '../app_version.dart';
import '../services/app_update_service.dart';
import '../models/account_model.dart';
import '../services/account_vault_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/background_permission_service.dart';
import '../services/config_backup_service.dart';
import '../services/offline_cache_service.dart';
import '../services/teacher_gradebook_service.dart';
import '../services/admin_vnedu_scanner_service.dart';

class AccountsScreen extends StatefulWidget {
  final AccountVaultService vault;
  final List<VnEduAccount> accounts;
  final AppAuthSettings settings;
  final LessonBellSettings bellSettings;
  final List<UnsignedAlertEntry> unsignedAlerts;
  final List<LessonEntry> lessons;
  final List<StudentEntry> students;
  final void Function(List<VnEduAccount>, AppAuthSettings) onDataChanged;
  final Future<void> Function(LessonBellSettings next) onBellSettingsChanged;
  final VoidCallback? onOpenCustomizeBottomBar;
  final Future<void> Function(bool clearCookies) onLoginNow;
  final Future<Map<String, dynamic>> Function()? onRunAdminApiScan;
  final Future<void> Function(String filePath, String fileName)?
      onShareAdminScanFile;
  final Future<Map<String, dynamic>> Function()? onDetectVnEduRoles;

  const AccountsScreen({
    super.key,
    required this.vault,
    required this.accounts,
    required this.settings,
    required this.bellSettings,
    this.unsignedAlerts = const [],
    this.lessons = const [],
    this.students = const [],
    required this.onDataChanged,
    required this.onBellSettingsChanged,
    this.onOpenCustomizeBottomBar,
    required this.onLoginNow,
    this.onRunAdminApiScan,
    this.onShareAdminScanFile,
    this.onDetectVnEduRoles,
  });

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen>
    with WidgetsBindingObserver {
  late TextEditingController _ssoCtrl;
  BackgroundPermissionStatus _bgPermStatus = const BackgroundPermissionStatus();
  bool _checkingPerms = false;
  TeachingAssignmentConfig _gradebookTeaching = const TeachingAssignmentConfig();
  String _activeTeachingSubject = '';
  bool _runningAdminScan = false;
  bool _detectingRoles = false;
  Map<String, dynamic>? _detectedRolesResult;
  Map<String, dynamic>? _adminScanResult;
  String? _adminScanError;

  static const int _kTabIndex = 4;
  int _lastStoreEpoch = AppSharedDataStore.instance.sessionEpoch;
  String _lastStoreNamHoc = AppSharedDataStore.instance.namHoc;
  int _lastStoreHocKy = AppSharedDataStore.instance.hocKy;
  bool _needsReload = false;

  void _resetScrollToTop() {
    final ctrl = PrimaryScrollController.maybeOf(context);
    if (ctrl != null && ctrl.hasClients) ctrl.jumpTo(0);
  }

  void _onActiveTabChanged() {
    if (!mounted) return;
    if (AppSharedDataStore.instance.activeTabIndex == _kTabIndex && _needsReload) {
      _needsReload = false;
      _resetScrollToTop();
      setState(() {});
    }
  }

  void _onSharedStoreChanged() {
    if (!mounted) return;
    final st = AppSharedDataStore.instance;
    if (_lastStoreEpoch != st.sessionEpoch ||
        _lastStoreNamHoc != st.namHoc ||
        _lastStoreHocKy != st.hocKy) {
      _lastStoreEpoch = st.sessionEpoch;
      _lastStoreNamHoc = st.namHoc;
      _lastStoreHocKy = st.hocKy;
      if (st.activeTabIndex != _kTabIndex) {
        _needsReload = true;
        return;
      }
      _needsReload = false;
      _resetScrollToTop();
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppSharedDataStore.instance.addTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.addListener(_onSharedStoreChanged);
    _ssoCtrl = TextEditingController(text: widget.settings.ssoUrl);
    _refreshBgPermissions();
    AppUpdateService.instance.isAutoDownloadEnabled().then((v) {
      if (mounted) setState(() => _autoDownloadUpdate = v);
    });
    AdminVnEduScannerService.loadSavedSummary().then((saved) {
      if (mounted && saved != null) {
        setState(() => _adminScanResult = saved);
      }
    });
    TeacherGradebookService.instance.loadTeachingConfig().then((cfg) {
      if (mounted) {
        setState(() {
          _gradebookTeaching = cfg;
          if (_activeTeachingSubject.isEmpty && cfg.subjects.isNotEmpty) {
            _activeTeachingSubject = cfg.subjects.first;
          }
        });
      }
    });
    if (Platform.isAndroid) {
    }
  }

  @override
  void didUpdateWidget(covariant AccountsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.ssoUrl != widget.settings.ssoUrl &&
        _ssoCtrl.text != widget.settings.ssoUrl) {
      _ssoCtrl.text = widget.settings.ssoUrl;
    }
  }

  @override
  void dispose() {
    AppSharedDataStore.instance.removeTabListener(_onActiveTabChanged);
    AppSharedDataStore.instance.removeListener(_onSharedStoreChanged);
    WidgetsBinding.instance.removeObserver(this);
    _ssoCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshBgPermissions();
    }
  }

  Future<void> _refreshBgPermissions() async {
    if (!BackgroundPermissionService.instance.isAndroid) return;
    if (mounted) setState(() => _checkingPerms = true);
    final st = await BackgroundPermissionService.instance.checkStatus();
    if (mounted) {
      setState(() {
        _bgPermStatus = st;
        _checkingPerms = false;
      });
    }
  }

  Widget _buildPermissionRow({
    required String title,
    required bool granted,
    required String grantedLabel,
    required String missingLabel,
    required VoidCallback onTapFix,
    String? grantedActionLabel,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = granted
        ? (isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D))
        : (isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(
            granted ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
            size: 19,
            color: color,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
                Text(
                  granted ? grantedLabel : missingLabel,
                  style: TextStyle(fontSize: 12.5, color: color),
                ),
              ],
            ),
          ),
          if (!granted || grantedActionLabel != null)
            TextButton(
              onPressed: onTapFix,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              ),
              child: Text(granted ? grantedActionLabel! : 'Cấp quyền'),
            ),
        ],
      ),
    );
  }

  Future<void> _updateSettings(AppAuthSettings next) async {
    widget.onDataChanged(widget.accounts, next);
    try {
      await widget.vault.saveSettings(next);
    } catch (_) {}
  }

  Future<void> _pickCustomLeadMinutes() async {
    final ctrl = TextEditingController(
      text: widget.bellSettings.leadMinutes.toString(),
    );
    final res = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tự nhập số phút báo trước'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Báo trước giờ vào lớp',
            suffixText: 'phút',
            helperText: 'Nhập từ 0 đến 60 phút (ví dụ: 3, 7, 20...)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              final v = int.tryParse(ctrl.text.trim());
              if (v == null) return;
              Navigator.pop(ctx, v.clamp(0, 60));
            },
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (res != null) {
      await widget.onBellSettingsChanged(
        widget.bellSettings.copyWith(leadMinutes: res),
      );
    }
  }

  Future<void> _pickLbgReminderTime() async {
    final init = LessonBellSettings.parseTimeOfDay(
      widget.bellSettings.lbgNextWeekReminderTime,
      const TimeOfDay(hour: 8, minute: 0),
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: init,
      helpText: 'Chọn giờ nhắc tạo LBG tuần sau',
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await widget.onBellSettingsChanged(
      widget.bellSettings.copyWith(lbgNextWeekReminderTime: formatted),
    );
  }

  Future<void> _pickEndOfDayReminderTime() async {
    final init = LessonBellSettings.parseTimeOfDay(
      widget.bellSettings.endOfDayUnsignedReminderTime,
      const TimeOfDay(hour: 20, minute: 0),
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: init,
      helpText: 'Chọn giờ hiển thị tiết chưa ký SĐB cuối ngày',
    );
    if (picked == null) return;
    final formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
    await widget.onBellSettingsChanged(
      widget.bellSettings.copyWith(endOfDayUnsignedReminderTime: formatted),
    );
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
    final userCtrl = TextEditingController(text: existing?.username ?? '');
    final passCtrl = TextEditingController(text: existing?.password ?? '');
    bool obscure = true;
    bool passwordUnlocked = existing == null;
    bool authenticating = false;
    bool isDefault = existing?.isDefault ?? widget.accounts.isEmpty;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final cs = Theme.of(ctx).colorScheme;
          final syncedName = (existing?.label ?? '').trim();
          final hasSyncedTeacherName =
              syncedName.isNotEmpty && syncedName != (existing?.username ?? '').trim();

          return AlertDialog(
            title: Text(existing == null ? 'Thêm tài khoản vnEdu' : 'Sửa tài khoản vnEdu'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          hasSyncedTeacherName
                              ? Icons.badge_rounded
                              : Icons.auto_awesome_rounded,
                          size: 16,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            hasSyncedTeacherName
                                ? 'Giáo viên: $syncedName'
                                : 'Tên giáo viên sẽ tự động cập nhật sau khi đăng nhập vnEdu thành công.',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: hasSyncedTeacherName
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ],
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
                      helperText: existing != null && !passwordUnlocked
                          ? 'Bấm biểu tượng mắt để xác minh khóa màn hình và xem mật khẩu'
                          : null,
                      helperMaxLines: 2,
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: obscure
                            ? (passwordUnlocked
                                ? 'Hiện mật khẩu'
                                : 'Xác minh mở khóa để xem mật khẩu')
                            : 'Ẩn mật khẩu',
                        icon: authenticating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(obscure ? Icons.visibility : Icons.visibility_off),
                        onPressed: authenticating
                            ? null
                            : () async {
                                if (!obscure) {
                                  setDialogState(() => obscure = true);
                                  return;
                                }
                                if (!passwordUnlocked) {
                                  setDialogState(() => authenticating = true);
                                  final ok = await BackgroundPermissionService.instance
                                      .authenticateDevice(
                                    title: 'Xác minh mở khóa điện thoại',
                                    reason:
                                        'Xác minh để xem lại mật khẩu tài khoản vnEdu',
                                  );
                                  if (!ctx.mounted) return;
                                  setDialogState(() {
                                    authenticating = false;
                                    if (ok) {
                                      passwordUnlocked = true;
                                      obscure = false;
                                    }
                                  });
                                  if (!ok && mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Chưa xác minh mở khóa điện thoại nên không thể xem mật khẩu.',
                                        ),
                                      ),
                                    );
                                  }
                                } else {
                                  setDialogState(() => obscure = false);
                                }
                              },
                      ),
                    ),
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
          );
        },
      ),
    );

    if (saved == true) {
      final cleanUser = userCtrl.text.trim();
      final currentSingle = widget.accounts.isNotEmpty ? widget.accounts.first : existing;
      final isSwitchingUser = currentSingle != null &&
          currentSingle.username.trim().isNotEmpty &&
          currentSingle.username.trim().toLowerCase() != cleanUser.toLowerCase();

      if (isSwitchingUser && mounted) {
        final confirmSwitch = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (dCtx) => AlertDialog(
            title: const Text('Đổi sang tài khoản vnEdu khác?'),
            content: Text(
              'Máy đang lưu dữ liệu của tài khoản "${currentSingle.label.isNotEmpty ? currentSingle.label : currentSingle.username}".\n\n'
              '• Chọn "Giữ tài khoản cũ" để tiếp tục dùng dữ liệu hiện có.\n'
              '• Chọn "Dùng tài khoản mới" sẽ XÓA TOÀN BỘ dữ liệu cục bộ cũ để tránh sai lệch giữa 2 tài khoản.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dCtx, false),
                child: const Text('Giữ tài khoản cũ'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                onPressed: () => Navigator.pop(dCtx, true),
                child: const Text('Dùng tài khoản mới (Xóa dữ liệu cũ)'),
              ),
            ],
          ),
        );
        if (confirmSwitch != true) return;
        await widget.vault.wipeAllUserDataForAccountSwitch();
        await AppSharedDataStore.instance.resetForNewAccount();
      }

      final preservedLabel =
          (currentSingle != null && currentSingle.username.trim().toLowerCase() == cleanUser.toLowerCase())
              ? currentSingle.label.trim()
              : '';
      final acc = VnEduAccount(
        id: isSwitchingUser
            ? DateTime.now().millisecondsSinceEpoch.toString()
            : (currentSingle?.id ?? DateTime.now().millisecondsSinceEpoch.toString()),
        label: preservedLabel,
        username: cleanUser,
        password: passCtrl.text,
        isDefault: true,
      );
      final updated = await widget.vault.upsertAccount(acc);
      widget.onDataChanged(updated, widget.settings);
      if (isSwitchingUser) {
        await widget.onLoginNow(true);
      }
    }
  }

  Widget _buildAutoDismissTile({
    required bool value,
    required ValueChanged<bool> onChanged,
    String durationLabel = '20 giây',
  }) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.only(top: 2, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isDark
              ? Colors.white.withValues(alpha: 0.04)
              : Colors.blueGrey.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.blueGrey.withValues(alpha: 0.16),
          ),
        ),
        child: Row(
          children: [
            Icon(
              value ? Icons.timer_off_outlined : Icons.push_pin_outlined,
              size: 15,
              color: value
                  ? (isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8))
                  : (isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309)),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Tự tắt thông báo sau $durationLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            Transform.scale(
              scale: 0.78,
              alignment: Alignment.centerRight,
              child: Switch(
                value: value,
                onChanged: onChanged,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _themeLabel(String mode) {
    switch (mode) {
      case 'light':
        return 'Sáng';
      case 'dark':
        return 'Tối';
      default:
        return 'Theo máy';
    }
  }

  Widget _buildAlarmSectionHeader(BuildContext context, IconData icon, String title) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: cs.primary),
        const SizedBox(width: 6),
        Text(
          title,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: cs.primary,
          ),
        ),
      ],
    );
  }

  bool _backupBusy = false;
  bool _checkingAppUpdate = false;
  bool _autoDownloadUpdate = true;

  Future<void> _exportConfigBackupFile() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final res = await ConfigBackupService.instance.shareBackupFile();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Đã tạo file sao lưu (${res['keyCount']} mục cài đặt). Hãy lưu vào Zalo Cloud hoặc Google Drive.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi xuất sao lưu: $e')),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _copyConfigBackupText() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final jsonStr = await ConfigBackupService.instance.exportJsonString(pretty: false);
      await Clipboard.setData(ClipboardData(text: jsonStr));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Đã copy mã sao lưu vào bộ nhớ tạm! Bạn có thể dán gửi vào Zalo Cloud.'),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi copy sao lưu: $e')),
      );
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _confirmAndApplyBackup(String rawJson) async {
    final info = ConfigBackupService.instance.inspectBackupJson(rawJson);
    if (!info.ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(info.error ?? 'Tệp sao lưu không hợp lệ.')),
      );
      return;
    }
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Xác nhận khôi phục cấu hình'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Phiên bản sao lưu: v${info.appVersion.isEmpty ? '?' : info.appVersion}'),
            if (info.exportedAt.isNotEmpty) Text('Thời gian sao lưu: ${info.exportedAt}'),
            Text('Số mục cài đặt: ${info.keyCount} mục'),
            if (info.sections.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Bao gồm: ${info.sections.join(', ')}',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              'Các cài đặt hiện tại sẽ được thay bằng bản sao lưu này (tài khoản và mật khẩu đăng nhập giữ nguyên).',
              style: TextStyle(fontSize: 12.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Khôi phục ngay'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _backupBusy = true);
    try {
      final res = await ConfigBackupService.instance.restoreFromJsonString(rawJson);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(res.message),
          duration: const Duration(seconds: 5),
        ),
      );
      if (res.ok) {
        try {
          final nextAuth = await widget.vault.loadSettings();
          final nextBell = await LessonAlarmService.instance.loadSettings();
          widget.onDataChanged(widget.accounts, nextAuth);
          await widget.onBellSettingsChanged(nextBell);
        } catch (_) {}
      }
    } finally {
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  Future<void> _openRestoreOptionsSheet() async {
    if (_backupBusy) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Khôi phục cấu hình',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.folder_open_rounded),
                title: const Text('Chọn file sao lưu (.json) từ máy'),
                subtitle: const Text('Chọn file VnEdu_Tools_DNT_Backup_*.json đã tải về'),
                onTap: () => Navigator.pop(ctx, 'file'),
              ),
              ListTile(
                leading: const Icon(Icons.content_paste_go_rounded),
                title: const Text('Dán mã sao lưu (từ Zalo / bộ nhớ tạm)'),
                subtitle: const Text('Dán đoạn mã JSON đã copy trước đó'),
                onTap: () => Navigator.pop(ctx, 'paste'),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == 'file') {
      final picked = await BackgroundPermissionService.instance.pickBackupJsonFile();
      if (!mounted || picked == null) return;
      if (picked['ok'] != true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text((picked['error'] ?? 'Không đọc được tệp đã chọn.').toString())),
        );
        return;
      }
      final content = (picked['content'] ?? '').toString();
      await _confirmAndApplyBackup(content);
    } else if (choice == 'paste') {
      final ctrl = TextEditingController();
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      if (clip?.text != null && clip!.text!.trim().startsWith('{')) {
        ctrl.text = clip.text!.trim();
      }
      if (!mounted) return;
      final pasted = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Dán mã sao lưu'),
          content: TextField(
            controller: ctrl,
            maxLines: 6,
            decoration: const InputDecoration(
              hintText: 'Dán nội dung JSON sao lưu vào đây...',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Hủy'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('Kiểm tra'),
            ),
          ],
        ),
      );
      ctrl.dispose();
      if (pasted != null && pasted.trim().isNotEmpty) {
        await _confirmAndApplyBackup(pasted);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final alarmParts = <String>[
      if (widget.bellSettings.enabled)
        'Vào tiết (${widget.bellSettings.morningStart})'
      else
        'Tắt báo tiết',
      if (widget.bellSettings.endOfDayUnsignedReminderEnabled)
        'Nhắc SĐB ${widget.bellSettings.endOfDayUnsignedReminderTime}',
      if (widget.bellSettings.lbgNextWeekReminderEnabled)
        'LBG ${LessonAlarmService.weekdayLabel(widget.bellSettings.lbgNextWeekReminderWeekday)}',
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        // 0. NỔI BẬT TRÊN CÙNG: GÓI VIP & VAI TRÒ VNEDU
        _buildVipRolesAndMatrixCard(cs),
        const SizedBox(height: 12),
        // 0.5. NĂM HỌC & HỌC KỲ MẶC ĐỊNH (TÁCH KHO DỮ LIỆU THEO NĂM HỌC)
        _buildAcademicPeriodCard(cs),
        const SizedBox(height: 12),
        // 1. TÀI KHOẢN & ĐĂNG NHẬP VNEDU
        Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.manage_accounts_rounded, color: cs.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Tài khoản vnEdu (1 tài khoản/máy)',
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (widget.accounts.isEmpty)
                      FilledButton.icon(
                        onPressed: () => _showAccountEditor(),
                        icon: const Icon(Icons.login_rounded, size: 17),
                        label: const Text('Thiết lập'),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (widget.accounts.isEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Chưa có tài khoản vnEdu. Bấm "Thiết lập" để lưu 1 tài khoản duy nhất (mã hóa an toàn trên máy) giúp tự động đăng nhập & chống lẫn dữ liệu.',
                      style: TextStyle(fontSize: 13),
                    ),
                  )
                else
                  Builder(
                    builder: (_) {
                      final acc = widget.accounts.first;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cs.primary.withValues(alpha: 0.45),
                          ),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.verified_user_rounded,
                            color: cs.primary,
                          ),
                          title: Text(
                            acc.label.isNotEmpty ? acc.label : acc.username,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: Text('${acc.username}  •  Tài khoản duy nhất'),
                          trailing: PopupMenuButton<String>(
                            onSelected: (v) async {
                              if (v == 'use') {
                                await widget.onLoginNow(true);
                              } else if (v == 'edit') {
                                await _showAccountEditor(existing: acc);
                              } else if (v == 'delete') {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (dCtx) => AlertDialog(
                                    title: const Text('Đăng xuất & xóa tài khoản?'),
                                    content: const Text(
                                      'Ứng dụng chỉ dùng 1 tài khoản duy nhất. Xóa tài khoản này sẽ xóa toàn bộ dữ liệu đồng bộ cũ trên máy để tránh sai lệch khi đăng nhập tài khoản mới.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () => Navigator.pop(dCtx, false),
                                        child: const Text('Hủy'),
                                      ),
                                      FilledButton(
                                        style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
                                        onPressed: () => Navigator.pop(dCtx, true),
                                        child: const Text('Xóa & dọn dữ liệu'),
                                      ),
                                    ],
                                  ),
                                );
                                if (ok == true) {
                                  await widget.vault.wipeAllUserDataForAccountSwitch();
                                  await AppSharedDataStore.instance.resetForNewAccount();
                                  final updated = await widget.vault.deleteAccount(acc.id);
                                  widget.onDataChanged(updated, widget.settings);
                                }
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'use',
                                child: Text('🔑 Đăng nhập lại'),
                              ),
                              PopupMenuItem(
                                value: 'edit',
                                child: Text('✏️ Sửa / Đổi tài khoản'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('🗑️ Xóa tài khoản & dọn dữ liệu'),
                              ),
                            ],
                          ),
                          onTap: () => widget.onLoginNow(true),
                        ),
                      );
                    },
                  ),
                const Divider(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: widget.settings.autoLogin,
                  title: const Text(
                    'Tự động điền & đăng nhập SSO',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Tự điền tài khoản mặc định tại user.vnedu.vn/sso',
                    style: TextStyle(fontSize: 12),
                  ),
                  onChanged: (v) =>
                      _updateSettings(widget.settings.copyWith(autoLogin: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: widget.settings.autoSyncAllOnWifi,
                  title: const Text(
                    'Tự động tải ngầm dữ liệu khi có Wi-Fi',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Chỉ tự tải ngầm khi kết nối Wi-Fi, giới hạn luồng nhẹ để không nghẽn mạng. Ưu tiên: TKB & nhắc việc → Ký số & Sơ kết → SĐB cá nhân → SĐB toàn trường & ảnh HS.',
                    style: TextStyle(fontSize: 12),
                  ),
                  onChanged: (v) => _updateSettings(
                    widget.settings.copyWith(autoSyncAllOnWifi: v),
                  ),
                ),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(top: 6),
                    title: Text(
                      'Đường dẫn SSO & Đăng nhập thủ công',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                    children: [
                      TextField(
                        controller: _ssoCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Link đăng nhập SSO vnEdu',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 10),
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
                                    const SnackBar(
                                        content: Text('Đã lưu cấu hình đường dẫn')),
                                  );
                                }
                              },
                              icon: const Icon(Icons.save_outlined, size: 18),
                              label: const Text('Lưu link'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () => widget.onLoginNow(true),
                              icon: const Icon(Icons.login_rounded, size: 18),
                              label: const Text('Đăng nhập ngay'),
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

        const SizedBox(height: 12),

        // 2. GIAO DIỆN & CỠ CHỮ
        Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: Icon(Icons.palette_outlined, color: cs.primary),
            title: const Text(
              'Giao diện & Cỡ chữ',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            subtitle: Text(
              '${_themeLabel(widget.settings.themeMode)} • ${appVipThemeSpec(widget.settings.vipThemeTier).badge} • Cỡ chữ ${(widget.settings.fontScale * 100).round()}%',
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Chế độ hiển thị',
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
                        await _updateSettings(
                            widget.settings.copyWith(themeMode: mode));
                      },
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Chủ đề theo gói VIP & Admin',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Đồng bộ màu chủ đạo, thanh tiêu đề, nút bấm & huy hiệu trên toàn ứng dụng',
                    style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Column(
                    children: [
                      for (final spec in kAppVipThemes) ...[
                        (() {
                          final isDark =
                              Theme.of(context).brightness == Brightness.dark;
                          final selected =
                              widget.settings.vipThemeTier == spec.id;
                          final isAdmin = spec.id == 'admin';
                          final isBgh = spec.id == 'bgh';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () async {
                                appVipThemeNotifier.value = spec.id;
                                await _updateSettings(
                                  widget.settings
                                      .copyWith(vipThemeTier: spec.id),
                                );
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 9),
                                decoration: BoxDecoration(
                                  gradient: selected
                                      ? LinearGradient(
                                          begin: Alignment.centerLeft,
                                          end: Alignment.centerRight,
                                          colors: spec.gradientColors
                                              .map((c) => c.withValues(
                                                  alpha: isDark ? 0.28 : 0.16))
                                              .toList(),
                                        )
                                      : null,
                                  color: selected
                                      ? null
                                      : (isDark
                                          ? Colors.white.withValues(alpha: 0.04)
                                          : const Color(0xFFF8FAFC)),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: selected
                                        ? (isDark
                                            ? spec.darkPrimary
                                            : spec.lightPrimary)
                                        : cs.outlineVariant
                                            .withValues(alpha: 0.6),
                                    width: selected ? 1.6 : 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: spec.gradientColors,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                        boxShadow: [
                                          BoxShadow(
                                            color: spec.gradientColors.first
                                                .withValues(alpha: 0.32),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        spec.icon,
                                        size: 18,
                                        color: isBgh
                                            ? const Color(0xFF291502)
                                            : Colors.white,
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
                                              Flexible(
                                                child: Text(
                                                  spec.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w800,
                                                    color: isAdmin && selected
                                                        ? (isDark
                                                            ? spec.darkPrimary
                                                            : spec.lightPrimary)
                                                        : cs.onSurface,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 7,
                                                        vertical: 2),
                                                decoration: BoxDecoration(
                                                  gradient: LinearGradient(
                                                    colors: [
                                                      spec.badgeBgStart,
                                                      spec.badgeBgEnd,
                                                    ],
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                          999),
                                                ),
                                                child: Text(
                                                  spec.badge,
                                                  style: TextStyle(
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w900,
                                                    color: spec.badgeFg,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 1),
                                          Text(
                                            spec.subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      selected
                                          ? Icons.check_circle_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      size: 20,
                                      color: selected
                                          ? (isDark
                                              ? spec.darkPrimary
                                              : spec.lightPrimary)
                                          : cs.onSurfaceVariant
                                              .withValues(alpha: 0.45),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        })(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Icon(Icons.brightness_6_rounded,
                          size: 17, color: cs.primary),
                      const SizedBox(width: 6),
                      const Text(
                        'Độ rực rỡ chủ đề VIP:',
                        style: TextStyle(
                            fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      Text(
                        '${(widget.settings.displayBrightness * 100).round()}%',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Slider(
                    value: widget.settings.displayBrightness.clamp(0.55, 1.0),
                    min: 0.55,
                    max: 1.0,
                    divisions: 9,
                    label:
                        '${(widget.settings.displayBrightness * 100).round()}%',
                    onChanged: (v) {
                      appDisplayBrightnessNotifier.value = v;
                    },
                    onChangeEnd: (v) async {
                      appDisplayBrightnessNotifier.value = v;
                      await _updateSettings(
                        widget.settings.copyWith(displayBrightness: v),
                      );
                    },
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [
                        (label: 'Dịu mắt 70%', val: 0.70),
                        (label: 'Cân bằng 85%', val: 0.85),
                        (label: 'Rực rỡ 100%', val: 1.00),
                      ])
                        ChoiceChip(
                          label: Text(
                            preset.label,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: (widget.settings.displayBrightness -
                                      preset.val)
                                  .abs() <
                              0.03,
                          onSelected: (_) async {
                            appDisplayBrightnessNotifier.value = preset.val;
                            await _updateSettings(
                              widget.settings
                                  .copyWith(displayBrightness: preset.val),
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text(
                        'Cỡ chữ hiển thị:',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      const Spacer(),
                      Text(
                        '${(widget.settings.fontScale * 100).round()}%',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<double>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment<double>(
                          value: 0.90,
                          label: Text('Nhỏ', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        ButtonSegment<double>(
                          value: 1.00,
                          label: Text('Chuẩn', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        ButtonSegment<double>(
                          value: 1.10,
                          label: Text('Lớn', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        ButtonSegment<double>(
                          value: 1.20,
                          label: Text('Rất lớn', maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ],
                      selected: {
                        const [0.90, 1.00, 1.10, 1.20].reduce(
                          (a, b) => (widget.settings.fontScale - a).abs() <=
                                  (widget.settings.fontScale - b).abs()
                              ? a
                              : b,
                        )
                      },
                      onSelectionChanged: (sel) async {
                        final nextScale = sel.first;
                        appFontScaleNotifier.value = nextScale;
                        await _updateSettings(
                          widget.settings.copyWith(fontScale: nextScale),
                        );
                      },
                    ),
                  ),
                  Slider(
                    value: widget.settings.fontScale.clamp(0.85, 1.30),
                    min: 0.85,
                    max: 1.30,
                    divisions: 9,
                    label: '${(widget.settings.fontScale * 100).round()}%',
                    onChanged: (v) {
                      final rounded = (v * 20).round() / 20.0;
                      appFontScaleNotifier.value = rounded;
                    },
                    onChangeEnd: (v) async {
                      final rounded = (v * 20).round() / 20.0;
                      appFontScaleNotifier.value = rounded;
                      await _updateSettings(
                        widget.settings.copyWith(fontScale: rounded),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),

        // 3. NHẬN DIỆN KHUÔN MẶT HỌC SINH (AI)

        const SizedBox(height: 12),

        // 4. BÁO THỨC & NHẮC NHỞ LỊCH DẠY (Gom Báo thức tiết dạy + Thông báo SĐB + Nhắc LBG tuần sau)
        Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: Icon(Icons.alarm_on_rounded, color: cs.primary),
            title: const Text(
              'Báo thức & Nhắc nhở lịch dạy',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            subtitle: Text(
              alarmParts.join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildAlarmSectionHeader(
                      context, Icons.schedule_rounded, 'Khung giờ & Báo thức vào tiết'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.enabled,
                    title: const Text(
                      'Bật báo thức nhắc tiết dạy',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Tự tính giờ từng tiết trên TKB và nhắc trước khi vào lớp',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(enabled: v),
                      );
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.allGranted) {
                          await BackgroundPermissionService.instance
                              .requestAllPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickSessionStartTime(isMorning: true),
                          icon: const Icon(Icons.wb_sunny_outlined, size: 18),
                          label: Text(
                              'Sáng: ${widget.bellSettings.morningStart}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => _pickSessionStartTime(isMorning: false),
                          icon: const Icon(Icons.nights_stay_outlined, size: 18),
                          label: Text(
                              'Chiều: ${widget.bellSettings.afternoonStart}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: const [35, 40, 45, 50].contains(widget.bellSettings.periodMinutes)
                              ? widget.bellSettings.periodMinutes
                              : 45,
                          isDense: true,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Thời lượng tiết',
                            contentPadding:
                                EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          ),
                          items: const [35, 40, 45, 50]
                              .map((m) => DropdownMenuItem<int>(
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
                          value: const [0, 5, 10].contains(widget.bellSettings.shortBreakMinutes)
                              ? widget.bellSettings.shortBreakMinutes
                              : 5,
                          isDense: true,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Nghỉ chuyển tiết',
                            contentPadding:
                                EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          ),
                          items: const [0, 5, 10]
                              .map((m) => DropdownMenuItem<int>(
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
                          value: const [10, 15, 20, 25, 30].contains(widget.bellSettings.longBreakMinutes)
                              ? widget.bellSettings.longBreakMinutes
                              : 15,
                          isDense: true,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Ra chơi (sau T2)',
                            contentPadding:
                                EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          ),
                          items: const [10, 15, 20, 25, 30]
                              .map((m) => DropdownMenuItem<int>(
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
                      color: cs.primaryContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ví dụ khung giờ Sáng: '
                          'T1 ${widget.bellSettings.computePeriodTime('Sáng', 1).rangeLabel} • '
                          'T2 ${widget.bellSettings.computePeriodTime('Sáng', 2).rangeLabel} • '
                          'T3 ${widget.bellSettings.computePeriodTime('Sáng', 3).rangeLabel}',
                          style: const TextStyle(
                              fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Ví dụ khung giờ Chiều: '
                          'T1 ${widget.bellSettings.computePeriodTime('Chiều', 1).rangeLabel} • '
                          'T2 ${widget.bellSettings.computePeriodTime('Chiều', 2).rangeLabel} • '
                          'T3 ${widget.bellSettings.computePeriodTime('Chiều', 3).rangeLabel}',
                          style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.onlyFirstAndGapped,
                    title: const Text(
                      'Chỉ báo tiết đầu buổi & tiết giãn cách',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'Ví dụ dạy T1-T2 liền chỉ báo trước T1; dạy T1 và T3 sẽ báo trước T1 và T3',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) => widget.onBellSettingsChanged(
                      widget.bellSettings.copyWith(onlyFirstAndGapped: v),
                    ),
                  ),
                  const Text(
                    'Báo trước giờ vào lớp:',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ...[0, 3, 5, 10, 15].map(
                        (m) => ChoiceChip(
                          label: Text(m == 0 ? 'Đúng giờ' : 'Trước $m phút'),
                          selected: widget.bellSettings.leadMinutes == m,
                          onSelected: (_) => widget.onBellSettingsChanged(
                            widget.bellSettings.copyWith(leadMinutes: m),
                          ),
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.edit_outlined, size: 16),
                        label: Text(
                          ![0, 3, 5, 10, 15].contains(widget.bellSettings.leadMinutes)
                              ? 'Tự nhập (${widget.bellSettings.leadMinutes}p)'
                              : 'Tự nhập...',
                        ),
                        backgroundColor:
                            ![0, 3, 5, 10, 15].contains(widget.bellSettings.leadMinutes)
                                ? cs.secondaryContainer
                                : null,
                        onPressed: _pickCustomLeadMinutes,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: const ['sound_vibrate', 'tts_vibrate', 'vibrate_only']
                            .contains(widget.bellSettings.alertMode)
                        ? widget.bellSettings.alertMode
                        : 'sound_vibrate',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Kiểu thông báo nhắc tiết',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'sound_vibrate',
                        child: Text('Chuông báo thức + Rung'),
                      ),
                      DropdownMenuItem(
                        value: 'tts_vibrate',
                        child: Text('Giọng nói tiếng Việt + Rung'),
                      ),
                      DropdownMenuItem(
                        value: 'vibrate_only',
                        child: Text('Chỉ Rung (Im lặng)'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        widget.onBellSettingsChanged(
                          widget.bellSettings.copyWith(
                            alertMode: v,
                            speakVietnamese: v == 'tts_vibrate',
                          ),
                        );
                      }
                    },
                  ),
                  if (widget.bellSettings.alertMode == 'tts_vibrate') ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: cs.secondaryContainer.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Đang bật đọc giọng nói tiếng Việt + Rung: "Chuẩn bị vào tiết..., tại lớp..."',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: widget.bellSettings.alarmVolumePercent > 100
                            ? const Color(0xFFF37021).withValues(alpha: 0.45)
                            : cs.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              widget.bellSettings.alarmVolumePercent == 0
                                  ? Icons.volume_off_rounded
                                  : (widget.bellSettings.alarmVolumePercent > 100
                                      ? Icons.campaign_rounded
                                      : Icons.volume_up_rounded),
                              size: 18,
                              color: widget.bellSettings.alarmVolumePercent > 100
                                  ? const Color(0xFFF37021)
                                  : cs.primary,
                            ),
                            const SizedBox(width: 6),
                            const Expanded(
                              child: Text(
                                'Âm lượng báo tiết & thông báo',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: (widget.bellSettings.alarmVolumePercent > 100
                                        ? const Color(0xFFF37021)
                                        : cs.primary)
                                    .withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                widget.bellSettings.alarmVolumePercent == 0
                                    ? 'Tắt tiếng'
                                    : (widget.bellSettings.alarmVolumePercent > 100
                                        ? '${widget.bellSettings.alarmVolumePercent}% • Boost'
                                        : '${widget.bellSettings.alarmVolumePercent}%'),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: widget.bellSettings.alarmVolumePercent > 100
                                      ? const Color(0xFFF37021)
                                      : cs.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          value: widget.bellSettings.alarmVolumePercent
                              .clamp(0, 500)
                              .toDouble(),
                          min: 0,
                          max: 500,
                          divisions: 50,
                          label: widget.bellSettings.alarmVolumePercent == 0
                              ? 'Tắt tiếng'
                              : '${widget.bellSettings.alarmVolumePercent}%',
                          onChanged: (v) {
                            widget.onBellSettingsChanged(
                              widget.bellSettings.copyWith(
                                alarmVolumePercent: v.round(),
                              ),
                            );
                          },
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '0–100%: âm lượng chuẩn • >100%: khuếch đại loa. Báo xong tự trả về âm lượng cũ của máy.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            TextButton.icon(
                              onPressed: () => LessonAlarmService.instance
                                  .speakSample(widget.bellSettings),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.play_arrow_rounded, size: 16),
                              label: const Text(
                                'Nghe thử',
                                style: TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.speakVietnamese,
                    title: const Text(
                      'Đọc lời nhắc tiếng Việt',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                    subtitle: const Text(
                      'Đọc to "Chuẩn bị vào tiết..., tại lớp..." khi báo nhắc',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) {
                      final nextMode = v
                          ? 'tts_vibrate'
                          : (widget.bellSettings.alertMode == 'tts_vibrate'
                              ? 'sound_vibrate'
                              : widget.bellSettings.alertMode);
                      widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          speakVietnamese: v,
                          alertMode: nextMode,
                        ),
                      );
                    },
                  ),
                  if (widget.bellSettings.enabled)
                    _buildAutoDismissTile(
                      value: widget.bellSettings.autoDismissLessonAlarm,
                      onChanged: (v) {
                        widget.onBellSettingsChanged(
                          widget.bellSettings.copyWith(autoDismissLessonAlarm: v),
                        );
                      },
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await LessonAlarmService.instance
                                .speakSample(widget.bellSettings);
                          },
                          icon: const Icon(Icons.record_voice_over_outlined, size: 18),
                          label: const Text('Nghe thử giọng',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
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
                                  content: Text('Sẽ đổ chuông thử sau 5 giây nữa!'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.notifications_active_outlined, size: 18),
                          label: const Text('Test chuông (5s)',
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 24),
                  _buildAlarmSectionHeader(
                      context,
                      Icons.screen_lock_portrait_rounded,
                      'Thông báo ghim & Màn hình khóa'),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    value: const [
                      'off',
                      'shade_only',
                      'shade_and_lockscreen',
                    ].contains(widget.bellSettings.liveLessonDisplayMode)
                        ? widget.bellSettings.liveLessonDisplayMode
                        : 'shade_and_lockscreen',
                    isDense: true,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Hiển thị tiết đang/sắp dạy (xổ TKB cả ngày)',
                      prefixIcon: Icon(Icons.schedule_send_rounded, size: 19),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'off',
                        child: Text('Không hiển thị'),
                      ),
                      DropdownMenuItem(
                        value: 'shade_only',
                        child: Text('Chỉ thanh thông báo'),
                      ),
                      DropdownMenuItem(
                        value: 'shade_and_lockscreen',
                        child: Text('Thanh thông báo & màn hình khóa'),
                      ),
                    ],
                    onChanged: (mode) async {
                      if (mode == null) return;
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          liveLessonDisplayMode: mode,
                        ),
                      );
                      if (mode == 'shade_and_lockscreen' && context.mounted) {
                        await BackgroundPermissionService.instance
                            .ensureLiveLessonLockScreenPermission(
                          context,
                          forceIfXiaomiUnconfirmed: true,
                        );
                        await _refreshBgPermissions();
                      } else if (mode != 'off') {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.lockScreenTodoPinned,
                    title: const Text(
                      'Ghim tóm tắt việc cần làm ngoài màn hình khóa',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Hiển thị số tiết chưa ký SĐB, ký số SmartCA, LBG... ngay trên màn hình khóa',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          lockScreenTodoPinned: v,
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            await BackgroundPermissionService.instance
                                .openLiveLessonChannelSettings();
                            await _refreshBgPermissions();
                          },
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          icon: const Icon(Icons.settings_outlined, size: 16),
                          label: const Text(
                            'Cài đặt thông báo',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () async {
                            final ok = await BackgroundPermissionService.instance
                                .scheduleTestLiveLessonLockScreen();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    ok
                                        ? 'Đã hẹn sau 5 giây — hãy bấm nút nguồn KHÓA màn hình ngay để kiểm tra!'
                                        : 'Không thể hẹn thử thông báo (kiểm tra quyền Báo thức đúng giờ).',
                                  ),
                                  duration: const Duration(seconds: 5),
                                ),
                              );
                            }
                          },
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                          ),
                          icon: const Icon(Icons.screen_lock_portrait_rounded,
                              size: 16),
                          label: const Text(
                            'Thử màn hình khóa (5s)',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Mẹo Xiaomi/HyperOS: bấm "Cài đặt thông báo" → bật "Thông báo trên Màn hình khóa" ở trang chính VÀ trong kênh "Tiết dạy đang/sắp tới (Màn hình khóa)".',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),

                  const Divider(height: 24),
                  _buildAlarmSectionHeader(
                      context, Icons.edit_note_rounded, 'Thông báo Sổ đầu bài'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.autoSignAfterLessonEnabled,
                    title: const Text(
                      'Tự ký SĐB & cập nhật thống kê khi hết tiết',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Ngay sau khi kết thúc tiết học, tự động ký SĐB và cập nhật ngầm Thống kê ký số từ SĐB',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          autoSignAfterLessonEnabled: v,
                        ),
                      );
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.autoSignSdbNotificationEnabled,
                    title: const Text(
                      'Thông báo sau khi ký SĐB tự động',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Hiển thị thông báo ngay sau khi ứng dụng tự động ký xong Sổ đầu bài',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          autoSignSdbNotificationEnabled: v,
                        ),
                      );
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),
                  if (widget.bellSettings.autoSignSdbNotificationEnabled)
                    _buildAutoDismissTile(
                      value: widget.bellSettings.autoDismissAutoSignSdb,
                      onChanged: (v) {
                        widget.onBellSettingsChanged(
                          widget.bellSettings.copyWith(autoDismissAutoSignSdb: v),
                        );
                      },
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.endOfDayUnsignedReminderEnabled,
                    title: const Text(
                      'Nhắc tiết chưa ký SĐB cuối ngày',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: Text(
                      'Gửi thông báo liệt kê các tiết chưa ký vào lúc ${widget.bellSettings.endOfDayUnsignedReminderTime} hằng ngày',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          endOfDayUnsignedReminderEnabled: v,
                        ),
                      );
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),
                  if (widget.bellSettings.endOfDayUnsignedReminderEnabled)
                    _buildAutoDismissTile(
                      value: widget.bellSettings.autoDismissUnsignedEod,
                      onChanged: (v) {
                        widget.onBellSettingsChanged(
                          widget.bellSettings.copyWith(autoDismissUnsignedEod: v),
                        );
                      },
                    ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _pickEndOfDayReminderTime,
                          icon: const Icon(Icons.schedule_rounded, size: 18),
                          label: Text(
                            'Giờ nhắc: ${widget.bellSettings.endOfDayUnsignedReminderTime}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.tonalIcon(
                          onPressed: () async {
                            await LessonAlarmService.instance
                                .testEndOfDayUnsignedReminder(
                              widget.bellSettings,
                              widget.unsignedAlerts,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Đã gửi thông báo xem thử tiết chưa ký SĐB!',
                                  ),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.notifications_active_outlined, size: 18),
                          label: const Text(
                            'Xem thử ngay',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),

                  const Divider(height: 24),
                  _buildAlarmSectionHeader(
                      context, Icons.event_note_rounded, 'Nhắc tạo Lịch báo giảng tuần sau'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.lbgNextWeekReminderEnabled,
                    title: const Text(
                      'Thông báo nhắc tạo LBG tuần sau',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: Text(
                      'Nếu đến ${LessonAlarmService.weekdayLabel(widget.bellSettings.lbgNextWeekReminderWeekday)} vẫn chưa tạo LBG tuần kế tiếp, ứng dụng sẽ cảnh báo trong Thông báo',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          lbgNextWeekReminderEnabled: v,
                        ),
                      );
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),
                  if (widget.bellSettings.lbgNextWeekReminderEnabled)
                    _buildAutoDismissTile(
                      value: widget.bellSettings.autoDismissLbgNextWeek,
                      onChanged: (v) {
                        widget.onBellSettingsChanged(
                          widget.bellSettings.copyWith(autoDismissLbgNextWeek: v),
                        );
                      },
                    ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: (widget.bellSettings.lbgNextWeekReminderWeekday >=
                                      DateTime.monday &&
                                  widget.bellSettings.lbgNextWeekReminderWeekday <=
                                      DateTime.sunday)
                              ? widget.bellSettings.lbgNextWeekReminderWeekday
                              : DateTime.saturday,
                          isDense: true,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Ngày nhắc trong tuần',
                            contentPadding:
                                EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          ),
                          items: const [
                            DateTime.monday,
                            DateTime.tuesday,
                            DateTime.wednesday,
                            DateTime.thursday,
                            DateTime.friday,
                            DateTime.saturday,
                            DateTime.sunday,
                          ]
                              .map((d) => DropdownMenuItem<int>(
                                    value: d,
                                    child: Text(LessonAlarmService.weekdayLabel(d)),
                                  ))
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              widget.onBellSettingsChanged(
                                widget.bellSettings.copyWith(
                                  lbgNextWeekReminderWeekday: v,
                                ),
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _pickLbgReminderTime,
                          icon: const Icon(Icons.notifications_active_outlined, size: 18),
                          label: Text(
                            'Giờ nhắc: ${widget.bellSettings.lbgNextWeekReminderTime}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _buildAlarmSectionHeader(
                      context, Icons.draw_rounded, 'Ký số SĐB điện tử (SmartCA)'),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.autoSyncKySoSdbEnabled,
                    title: const Text(
                      'Tự động tải dữ liệu Ký số SĐB',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Tự động kiểm tra danh sách SĐB chưa ký (GVBM & GVCN) mỗi khi đồng bộ vnEdu',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          autoSyncKySoSdbEnabled: v,
                        ),
                      );
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.kySoSdbReminderEnabled,
                    title: const Text(
                      'Nhắc nhở khi có file SĐB cần ký số',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Hiện cảnh báo trong tab Thông báo và gửi thông báo điện thoại khi có tệp chờ ký số',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          kySoSdbReminderEnabled: v,
                        ),
                      );
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: widget.bellSettings.soKetGvcnReminderEnabled,
                    title: const Text(
                      'Nhắc khi hết tuần chưa điền Sơ kết GVCN',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Tự kiểm tra số tuần theo LBG và báo nhắc trong Thông báo nếu hết tuần mà chưa điền Sơ kết',
                      style: TextStyle(fontSize: 12),
                    ),
                    onChanged: (v) async {
                      await widget.onBellSettingsChanged(
                        widget.bellSettings.copyWith(
                          soKetGvcnReminderEnabled: v,
                        ),
                      );
                      if (v) {
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await LessonAlarmService.instance.requestPermissions();
                          await _refreshBgPermissions();
                        }
                      }
                    },
                  ),

                  const Divider(height: 20),
                  Builder(
                    builder: (context) {
                      final discovered = <String>{};
                      for (final l in widget.lessons) {
                        final m = l.mon.trim();
                        if (m.isNotEmpty) discovered.add(m);
                      }
                      for (final a in widget.unsignedAlerts) {
                        final m = a.mon.trim();
                        if (m.isNotEmpty) discovered.add(m);
                      }
                      for (final s in widget.bellSettings.primaryAlertSubjects) {
                        final m = s.trim();
                        if (m.isNotEmpty) discovered.add(m);
                      }
                      final allSubjects = discovered.toList()..sort();
                      final selectedSet = widget.bellSettings.primaryAlertSubjects
                          .map(LessonBellSettings.normalizeSubjectKey)
                          .toSet();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.filter_list_alt,
                                  size: 18, color: Color(0xFF0068B7)),
                              const SizedBox(width: 6),
                              const Expanded(
                                child: Text(
                                  'Môn dạy chính (lọc cảnh báo SĐB & LBG)',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              if (allSubjects.isNotEmpty)
                                TextButton(
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    minimumSize: const Size(0, 30),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () async {
                                    final nextList = selectedSet.isEmpty
                                        ? allSubjects
                                        : <String>[];
                                    await widget.onBellSettingsChanged(
                                      widget.bellSettings.copyWith(
                                        primaryAlertSubjects: nextList,
                                      ),
                                    );
                                  },
                                  child: Text(
                                    selectedSet.isEmpty ? 'Chọn hết' : 'Bỏ lọc',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            selectedSet.isEmpty
                                ? 'Chưa tích môn nào → hiện đang cảnh báo tất cả môn. Tích chọn các môn dạy chính để bỏ qua các môn không liên quan.'
                                : 'Chỉ cảnh báo SĐB & LBG cho ${widget.bellSettings.primaryAlertSubjects.length} môn đã tích; các môn không tích sẽ được bỏ qua.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          if (allSubjects.isEmpty)
                            Text(
                              'Hãy đồng bộ LBG/SĐB trước để ứng dụng tự lấy danh sách môn học của bạn.',
                              style: TextStyle(
                                fontSize: 12,
                                fontStyle: FontStyle.italic,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: allSubjects.map((mon) {
                                final norm =
                                    LessonBellSettings.normalizeSubjectKey(mon);
                                final isChecked = selectedSet.contains(norm);
                                return FilterChip(
                                  label: Text(
                                    mon,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  selected: isChecked,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (val) async {
                                    final next = List<String>.from(
                                      widget.bellSettings.primaryAlertSubjects,
                                    );
                                    if (val) {
                                      if (!next.any((x) =>
                                          LessonBellSettings.normalizeSubjectKey(
                                              x) ==
                                          norm)) {
                                        next.add(mon);
                                      }
                                    } else {
                                      next.removeWhere((x) =>
                                          LessonBellSettings.normalizeSubjectKey(
                                              x) ==
                                          norm);
                                    }
                                    await widget.onBellSettingsChanged(
                                      widget.bellSettings.copyWith(
                                        primaryAlertSubjects: next,
                                      ),
                                    );
                                  },
                                );
                              }).toList(),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // 4A. TÙY CHỈNH THANH ĐIỀU HƯỚNG DƯỚI
        if (widget.onOpenCustomizeBottomBar != null) ...[
          Card(
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(Icons.view_carousel_outlined, color: cs.primary),
              title: const Text(
                'Tùy chỉnh thanh điều hướng dưới',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              subtitle: const Text(
                'Chọn và sắp xếp các mục hiển thị trên thanh điều hướng dưới cùng',
                style: TextStyle(fontSize: 12),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: widget.onOpenCustomizeBottomBar,
            ),
          ),
          const SizedBox(height: 12),
        ],

        // 4B. PHÂN CÔNG CHUYÊN MÔN (MÔN → LỚP ĐANG DẠY)
        Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: cs.primary.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.assignment_ind_outlined, color: cs.primary, size: 20),
            ),
            title: const Text(
              'Phân công chuyên môn',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            subtitle: Text(
              _gradebookTeaching.summaryText(),
              style: const TextStyle(fontSize: 12),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
              Builder(
                builder: (ctx) {
                  final classSet = <String>{..._gradebookTeaching.classes};
                  for (final list in _gradebookTeaching.subjectClasses.values) {
                    classSet.addAll(list);
                  }
                  for (final s in widget.students) {
                    if (s.lop.trim().isNotEmpty) classSet.add(s.lop.trim());
                  }
                  for (final l in widget.lessons) {
                    if (l.lop.trim().isNotEmpty) classSet.add(l.lop.trim());
                  }
                  final allClasses = classSet.toList()
                    ..sort(TeacherGradebookService.compareClassNames);
                  final byGrade = <String, List<String>>{};
                  for (final c in allClasses) {
                    final g = TeacherGradebookService.extractGradeLabel(c);
                    byGrade.putIfAbsent(g, () => <String>[]).add(c);
                  }
                  final gradeKeys = byGrade.keys.toList()
                    ..sort((a, b) {
                      final oa = TeacherGradebookService.extractGradeOrder(byGrade[a]!.first);
                      final ob = TeacherGradebookService.extractGradeOrder(byGrade[b]!.first);
                      return oa.compareTo(ob);
                    });

                  // Danh sách tất cả các môn: ưu tiên các môn PPCT chuẩn lên đầu, tiếp theo là các môn mở rộng & môn phát sinh từ LBG
                  const extraSchoolSubjects = <String>[
                    'Âm nhạc',
                    'Mĩ thuật',
                    'Vật lí',
                    'Hóa học',
                    'Sinh học',
                    'Lịch sử',
                    'Địa lí',
                    'GDKT & PL',
                    'GDQP & AN',
                    'Ngoại ngữ 2',
                    'Tiếng dân tộc',
                    'Tự chọn',
                    'Chào cờ',
                    'Sinh hoạt lớp',
                  ];
                  final allSubjects = <String>[];
                  final seenSubLower = <String>{};
                  void addSub(String raw) {
                    final s = raw.trim();
                    if (s.isEmpty) return;
                    final k = s.toLowerCase();
                    if (seenSubLower.add(k)) allSubjects.add(s);
                  }
                  // 1. Ưu tiên toàn bộ môn PPCT chuẩn đang hiển thị lên đầu
                  for (final s in TeacherGradebookService.defaultSubjects) {
                    addSub(s);
                  }
                  // 2. Các môn đã lưu nhưng ngoài danh sách PPCT chuẩn
                  for (final s in _gradebookTeaching.subjects) {
                    addSub(s);
                  }
                  // 3. Các môn xuất hiện trong LBG/TKB (nếu khớp tên chuẩn sẽ bỏ qua vì đã có ở mục 1)
                  for (final l in widget.lessons) {
                    final matched = TeacherGradebookService.matchDefaultSubject(l.mon);
                    addSub(matched ?? l.mon);
                  }
                  // 4. Các môn phổ thông / phân môn mở rộng khác
                  for (final s in extraSchoolSubjects) {
                    addSub(s);
                  }

                  final activeSub = allSubjects.contains(_activeTeachingSubject)
                      ? _activeTeachingSubject
                      : '';
                  final activeClasses = activeSub.isNotEmpty
                      ? List<String>.from(
                          _gradebookTeaching.subjectClasses[activeSub] ?? const <String>[],
                        )
                      : const <String>[];

                  // Chỉ giữ các môn có ít nhất 1 lớp được chọn (0 lớp = tự động bỏ chọn môn)
                  Future<void> saveMap(
                    Map<String, List<String>> nextMap, {
                    String? keepOpenSub,
                  }) async {
                    final cleanMap = <String, List<String>>{};
                    final cleanSubs = <String>[];
                    final unionCls = <String>{};
                    for (final s in allSubjects) {
                      final list = (nextMap[s] ?? const <String>[])
                          .where((e) => e.trim().isNotEmpty)
                          .toSet()
                          .toList()
                        ..sort(TeacherGradebookService.compareClassNames);
                      if (list.isNotEmpty) {
                        cleanSubs.add(s);
                        cleanMap[s] = list;
                        unionCls.addAll(list);
                      }
                    }
                    // Bảo toàn các môn ngoài allSubjects nếu có
                    for (final e in nextMap.entries) {
                      if (cleanMap.containsKey(e.key)) continue;
                      final list = e.value
                          .where((x) => x.trim().isNotEmpty)
                          .toSet()
                          .toList()
                        ..sort(TeacherGradebookService.compareClassNames);
                      if (list.isNotEmpty) {
                        cleanSubs.add(e.key);
                        cleanMap[e.key] = list;
                        unionCls.addAll(list);
                      }
                    }
                    final sortedUnion = unionCls.toList()
                      ..sort(TeacherGradebookService.compareClassNames);
                    await TeacherGradebookService.instance.saveTeachingConfig(
                      subjects: cleanSubs,
                      classes: sortedUnion,
                      subjectClasses: cleanMap,
                    );
                    if (mounted) {
                      setState(() {
                        _gradebookTeaching = TeachingAssignmentConfig(
                          subjects: cleanSubs,
                          classes: sortedUnion,
                          subjectClasses: cleanMap,
                        );
                        if (keepOpenSub != null) {
                          _activeTeachingSubject = keepOpenSub;
                        }
                      });
                    }
                  }

                  final assignedSubjectCount = _gradebookTeaching.subjects
                      .where((s) =>
                          (_gradebookTeaching.subjectClasses[s] ?? const []).isNotEmpty)
                      .length;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Thanh thao tác nhanh: Tự nhận từ LBG + Đặt lại
                      Row(
                        children: [
                          FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: () async {
                              final autoMap = <String, Set<String>>{};
                              for (final l in widget.lessons) {
                                final m = TeacherGradebookService.matchDefaultSubject(l.mon) ??
                                    l.mon.trim();
                                final cls = l.lop.trim();
                                if (m.isNotEmpty && cls.isNotEmpty) {
                                  autoMap.putIfAbsent(m, () => <String>{}).add(cls);
                                }
                              }
                              if (autoMap.isEmpty) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text('Chưa có dữ liệu LBG/TKB để tự nhận phân công chuyên môn.'),
                                  ),
                                );
                                return;
                              }
                              final mapOut = <String, List<String>>{
                                for (final e in autoMap.entries)
                                  e.key: (e.value.toList()
                                    ..sort(TeacherGradebookService.compareClassNames)),
                              };
                              await saveMap(mapOut, keepOpenSub: '');
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Đã nhận phân công chuyên môn ${mapOut.length} môn từ LBG.',
                                    ),
                                  ),
                                );
                              }
                            },
                            icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                            label: const Text(
                              'Tự nhận từ LBG',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                          ),
                          const Spacer(),
                          if (assignedSubjectCount > 0)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                foregroundColor: cs.onSurfaceVariant,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                              ),
                              onPressed: () => saveMap(const {}, keepOpenSub: ''),
                              icon: const Icon(Icons.restart_alt_rounded, size: 15),
                              label: const Text('Đặt lại', style: TextStyle(fontSize: 12)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Tiêu đề bảng môn học có cuộn gọn
                      Row(
                        children: [
                          Text(
                            'Môn học ($assignedSubjectCount/${allSubjects.length})',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: cs.onSurface,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Chạm môn để chọn lớp',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),

                      // Bảng môn học 2 cột có cuộn gọn (ưu tiên môn PPCT lên đầu)
                      Container(
                        constraints: const BoxConstraints(maxHeight: 196),
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: cs.outlineVariant.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Scrollbar(
                          thumbVisibility: true,
                          child: GridView.builder(
                            shrinkWrap: true,
                            padding: const EdgeInsets.only(right: 4),
                            itemCount: allSubjects.length,
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 6,
                              crossAxisSpacing: 6,
                              childAspectRatio: 3.15,
                            ),
                            itemBuilder: (_, idx) {
                              final mon = allSubjects[idx];
                              final cnt =
                                  (_gradebookTeaching.subjectClasses[mon] ?? const []).length;
                              final hasClasses = cnt > 0;
                              final isOpen = mon == activeSub;
                              return InkWell(
                                borderRadius: BorderRadius.circular(9),
                                onTap: () {
                                  setState(() {
                                    _activeTeachingSubject = isOpen ? '' : mon;
                                  });
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 130),
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: hasClasses
                                        ? cs.primary
                                        : (isOpen
                                            ? cs.primary.withValues(alpha: 0.14)
                                            : cs.surface.withValues(alpha: 0.72)),
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      width: isOpen ? 1.6 : 1,
                                      color: isOpen
                                          ? (hasClasses ? cs.onPrimary : cs.primary)
                                          : (hasClasses
                                              ? cs.primary
                                              : cs.outlineVariant.withValues(alpha: 0.5)),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          mon,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: (hasClasses || isOpen)
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: hasClasses
                                                ? cs.onPrimary
                                                : (isOpen ? cs.primary : cs.onSurface),
                                          ),
                                        ),
                                      ),
                                      if (hasClasses) ...[
                                        const SizedBox(width: 4),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: cs.onPrimary.withValues(alpha: 0.22),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '$cnt',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: cs.onPrimary,
                                            ),
                                          ),
                                        ),
                                      ] else if (isOpen)
                                        Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          size: 16,
                                          color: cs.primary,
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),

                      // Bảng chọn lớp chỉ hiện ra khi người dùng chạm vào 1 môn học
                      if (activeSub.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(11, 10, 11, 11),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest.withValues(alpha: 0.30),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: cs.primary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            'Môn $activeSub',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: cs.primary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 6, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: cs.primary.withValues(alpha: 0.14),
                                            borderRadius: BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            '${activeClasses.length}/${allClasses.length} lớp',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w800,
                                              color: cs.primary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (activeClasses.isNotEmpty)
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () {
                                        final nextMap = <String, List<String>>{
                                          for (final e
                                              in _gradebookTeaching.subjectClasses.entries)
                                            e.key: List<String>.from(e.value),
                                        };
                                        nextMap[activeSub] = <String>[];
                                        saveMap(nextMap, keepOpenSub: activeSub);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 3),
                                        child: Text(
                                          'Bỏ chọn',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(width: 2),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => setState(() => _activeTeachingSubject = ''),
                                    child: Padding(
                                      padding: const EdgeInsets.all(3),
                                      child: Icon(
                                        Icons.close_rounded,
                                        size: 16,
                                        color: cs.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (allClasses.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    'Hãy đồng bộ danh sách học sinh hoặc LBG trước để hiện danh sách lớp.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontStyle: FontStyle.italic,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              else
                                ...gradeKeys.map((gLabel) {
                                  final list = byGrade[gLabel]!;
                                  final selectedInGrade =
                                      list.where(activeClasses.contains).length;
                                  final allIn = selectedInGrade == list.length;
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 9),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              gLabel,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: cs.onSurface,
                                              ),
                                            ),
                                            const SizedBox(width: 5),
                                            Text(
                                              '($selectedInGrade/${list.length})',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: cs.onSurfaceVariant,
                                              ),
                                            ),
                                            const Spacer(),
                                            InkWell(
                                              borderRadius: BorderRadius.circular(6),
                                              onTap: () {
                                                final nextCls = Set<String>.from(activeClasses);
                                                if (allIn) {
                                                  nextCls.removeAll(list);
                                                } else {
                                                  nextCls.addAll(list);
                                                }
                                                final nextMap = <String, List<String>>{
                                                  for (final e in _gradebookTeaching
                                                      .subjectClasses.entries)
                                                    e.key: List<String>.from(e.value),
                                                };
                                                nextMap[activeSub] = nextCls.toList();
                                                saveMap(nextMap, keepOpenSub: activeSub);
                                              },
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(
                                                    horizontal: 6, vertical: 2),
                                                child: Text(
                                                  allIn ? 'Bỏ cả khối' : 'Chọn cả khối',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: cs.primary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 5),
                                        GridView.builder(
                                          shrinkWrap: true,
                                          physics: const NeverScrollableScrollPhysics(),
                                          itemCount: list.length,
                                          gridDelegate:
                                              const SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: 5,
                                            mainAxisSpacing: 6,
                                            crossAxisSpacing: 6,
                                            childAspectRatio: 2.15,
                                          ),
                                          itemBuilder: (_, idx) {
                                            final c = list[idx];
                                            final checked = activeClasses.contains(c);
                                            return InkWell(
                                              borderRadius: BorderRadius.circular(9),
                                              onTap: () {
                                                final nextCls = List<String>.from(activeClasses);
                                                if (!checked) {
                                                  if (!nextCls.contains(c)) nextCls.add(c);
                                                } else {
                                                  nextCls.remove(c);
                                                }
                                                final nextMap = <String, List<String>>{
                                                  for (final e in _gradebookTeaching
                                                      .subjectClasses.entries)
                                                    e.key: List<String>.from(e.value),
                                                };
                                                nextMap[activeSub] = nextCls;
                                                saveMap(nextMap, keepOpenSub: activeSub);
                                              },
                                              child: AnimatedContainer(
                                                duration: const Duration(milliseconds: 120),
                                                alignment: Alignment.center,
                                                decoration: BoxDecoration(
                                                  color: checked
                                                      ? cs.primary
                                                      : cs.surface.withValues(alpha: 0.65),
                                                  borderRadius: BorderRadius.circular(9),
                                                  border: Border.all(
                                                    color: checked
                                                        ? cs.primary
                                                        : cs.outlineVariant
                                                            .withValues(alpha: 0.55),
                                                  ),
                                                ),
                                                child: Text(
                                                  c,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: checked
                                                        ? FontWeight.w800
                                                        : FontWeight.w600,
                                                    color: checked
                                                        ? cs.onPrimary
                                                        : cs.onSurface,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 5. QUYỀN HỆ THỐNG & CHẠY NỀN
        Card(
          clipBehavior: Clip.antiAlias,
          margin: EdgeInsets.zero,
          child: ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            initiallyExpanded:
                BackgroundPermissionService.instance.isAndroid &&
                !_bgPermStatus.allGranted,
            leading: Icon(
              _bgPermStatus.allGranted
                  ? Icons.verified_user_outlined
                  : Icons.shield_outlined,
              color: BackgroundPermissionService.instance.isAndroid &&
                      !_bgPermStatus.allGranted
                  ? const Color(0xFFF37021)
                  : cs.primary,
            ),
            title: const Text(
              'Quyền hệ thống & Chạy nền',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
            subtitle: BackgroundPermissionService.instance.isAndroid
                ? Text(
                    _bgPermStatus.allGranted
                        ? 'Đã cấp đủ ${_bgPermStatus.grantedCount}/${_bgPermStatus.totalCount} quyền'
                        : 'Còn thiếu ${_bgPermStatus.missingCount} quyền — chạm để cấp',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: _bgPermStatus.allGranted
                          ? FontWeight.normal
                          : FontWeight.w600,
                      color: _bgPermStatus.allGranted
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFF37021),
                    ),
                  )
                : Text(
                    'Thông báo nhắc tiết, SĐB & LBG tuần sau',
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
              if (!BackgroundPermissionService.instance.isAndroid)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.notifications_active_rounded,
                      color: Theme.of(context).brightness == Brightness.dark
                          ? const Color(0xFF7DD3FC)
                          : const Color(0xFF0068B7)),
                  title: const Text(
                    'Cấp quyền thông báo nhanh',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: const Text(
                    'Cho phép thông báo nhắc tiết dạy, tiết chưa ký SĐB & LBG tuần sau',
                    style: TextStyle(fontSize: 12),
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () async {
                      await LessonAlarmService.instance.requestPermissions();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Đã gửi yêu cầu cấp quyền thông báo!'),
                          ),
                        );
                      }
                    },
                    child: const Text('Cấp quyền'),
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildPermissionRow(
                      title: 'Quyền gửi thông báo',
                      granted: _bgPermStatus.notificationsGranted,
                      grantedLabel: 'Đã bật thông báo',
                      missingLabel: 'Chưa bật — cần cấp để hiện nhắc tiết',
                      onTapFix: () async {
                        await LessonAlarmService.instance.requestPermissions();
                        final st = await BackgroundPermissionService.instance
                            .checkStatus();
                        if (!st.notificationsGranted) {
                          await BackgroundPermissionService.instance
                              .openAppNotificationSettings();
                        }
                        await _refreshBgPermissions();
                      },
                    ),
                    _buildPermissionRow(
                      title: 'Thông báo trên Màn hình khóa',
                      granted: _bgPermStatus.lockScreenNotifAllowed,
                      grantedLabel:
                          'Đã bật (nếu HyperOS vẫn ẩn, bấm "Mở" → kiểm tra kênh Màn hình khóa)',
                      missingLabel:
                          'Đang bị tắt — bấm "Cấp quyền" → bật "Thông báo trên Màn hình khóa"',
                      grantedActionLabel: 'Mở',
                      onTapFix: () async {
                        await BackgroundPermissionService.instance
                            .openLiveLessonChannelSettings();
                        await _refreshBgPermissions();
                      },
                    ),
                    _buildPermissionRow(
                      title: 'Chạy nền (Không tiết kiệm pin)',
                      granted: _bgPermStatus.ignoringBatteryOptimizations,
                      grantedLabel: 'Không bị hạn chế pin',
                      missingLabel: 'Đang bị hạn chế — dễ bị tắt báo thức ngầm',
                      onTapFix: () async {
                        await BackgroundPermissionService.instance
                            .requestIgnoreBatteryOptimizations();
                        await _refreshBgPermissions();
                      },
                    ),
                    _buildPermissionRow(
                      title: 'Báo thức đúng giờ',
                      granted: _bgPermStatus.canScheduleExactAlarms,
                      grantedLabel: 'Đã cấp quyền báo đúng phút',
                      missingLabel: 'Chưa cấp — báo thức có thể bị trễ',
                      onTapFix: () async {
                        await BackgroundPermissionService.instance
                            .requestExactAlarmPermission();
                        await _refreshBgPermissions();
                      },
                    ),
                    _buildPermissionRow(
                      title: 'Báo thức khi khóa màn hình',
                      granted: _bgPermStatus.canUseFullScreenIntent,
                      grantedLabel: 'Đã cho phép bật nhắc khi khóa máy',
                      missingLabel: 'Chưa bật — có thể bị ẩn khi tắt màn hình',
                      onTapFix: () async {
                        await BackgroundPermissionService.instance
                            .requestFullScreenIntentPermission();
                        await _refreshBgPermissions();
                      },
                    ),
                    _buildPermissionRow(
                      title: 'Đọc / lưu tệp giáo án',
                      granted: _bgPermStatus.storageGranted,
                      grantedLabel: 'Đã sẵn sàng chọn & tải tệp',
                      missingLabel: 'Chưa cấp — cần để tải lên giáo án (Android ≤ 12)',
                      onTapFix: () async {
                        await BackgroundPermissionService.instance
                            .requestStoragePermission();
                        await _refreshBgPermissions();
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _checkingPerms
                                ? null
                                : () async {
                                    await BackgroundPermissionService.instance
                                        .requestAllPermissions();
                                    await _refreshBgPermissions();
                                  },
                            icon: Icon(
                              _bgPermStatus.allGranted
                                  ? Icons.refresh_rounded
                                  : Icons.shield_outlined,
                              size: 18,
                            ),
                            label: Text(
                              _bgPermStatus.allGranted
                                  ? 'Kiểm tra lại'
                                  : 'Cấp nhanh tất cả',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () => BackgroundPermissionService.instance
                              .openAppBatterySettings(),
                          icon: const Icon(Icons.tune_rounded, size: 18),
                          label: const Text('Pin / Tự chạy'),
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.backup_rounded, size: 20, color: cs.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Sao lưu & Khôi phục cấu hình',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Lưu toàn bộ bảng thừa giờ, phụ cấp chung, môn dạy chính, báo thức, nhắc việc và cài đặt giáo án ra 1 file JSON để chuyển máy nhanh (không xuất mật khẩu tài khoản).',
                  style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _backupBusy ? null : _exportConfigBackupFile,
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text(
                          'Xuất file sao lưu',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _backupBusy ? null : _openRestoreOptionsSheet,
                        icon: const Icon(Icons.restore_rounded, size: 18),
                        label: const Text(
                          'Khôi phục',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _backupBusy ? null : _copyConfigBackupText,
                    icon: const Icon(Icons.copy_all_rounded, size: 16),
                    label: const Text('Copy mã sao lưu (dán nhanh vào Zalo Cloud)'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 14),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6)),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: Icon(Icons.downloading_rounded, color: cs.primary),
                  title: const Text(
                    'Tự động tải phiên bản mới',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    'Tự tải sẵn bản cập nhật ở nền và nhắc bạn ấn nút Cập nhật để cài đặt',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  value: _autoDownloadUpdate,
                  onChanged: (val) async {
                    setState(() => _autoDownloadUpdate = val);
                    await AppUpdateService.instance.setAutoDownloadEnabled(val);
                  },
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
            onPressed: _checkingAppUpdate
                ? null
                : () async {
                    setState(() => _checkingAppUpdate = true);
                    final info = await AppUpdateService.instance
                        .checkForUpdate(notifyIfNew: true);
                    if (!mounted) return;
                    setState(() => _checkingAppUpdate = false);
                    if (info != null) {
                      await AppUpdateService.instance
                          .showUpdateDialog(context, info);
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Bạn đang dùng phiên bản mới nhất (v$kAppVersion)',
                          ),
                        ),
                      );
                    }
                  },
            icon: _checkingAppUpdate
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_rounded, size: 18),
            label: Text(
              _checkingAppUpdate
                  ? 'Đang kiểm tra cập nhật...'
                  : 'Kiểm tra phiên bản mới',
            ),
          ),
              ],
            ),
          ),
        ),
        _buildAdminApiScannerCard(cs),
        const SizedBox(height: 12),
        Center(
          child: Text(
            'VnEdu Tools - DNT Mobile • Phiên bản v$kAppVersion\nZalo: 0345511996',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }

  Widget _buildAdminStatChip(ColorScheme cs, String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.28)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _runDetectVnEduRoles() async {
    if (_detectingRoles || widget.onDetectVnEduRoles == null) return;
    setState(() => _detectingRoles = true);
    try {
      final res = await widget.onDetectVnEduRoles!.call();
      if (res['ok'] == true) {
        AppSharedDataStore.instance.ingestRoleDetection(res);
      }
      if (!mounted) return;
      setState(() {
        _detectingRoles = false;
        _detectedRolesResult = res;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _detectingRoles = false;
        _detectedRolesResult = {'ok': false, 'error': e.toString()};
      });
    }
  }

  void _showVipMatrixSheet() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => DraggableScrollableSheet(
        initialChildSize: 0.82,
        minChildSize: 0.5,
        maxChildSize: 0.94,
        builder: (ctx, scrollCtrl) => Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: ListView(
            controller: scrollCtrl,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: isDark ? Colors.white24 : Colors.black12,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Bảng quyền lợi 4 gói VIP (v3.1.072)',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                'Mỗi gói cao hơn tự động kế thừa toàn bộ tính năng của các gói bên dưới.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: isDark ? Colors.white70 : Colors.black54,
                ),
              ),
              const SizedBox(height: 14),
              for (final tier in VipFeatureGate.tierOverviews)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tier.accent.withValues(alpha: isDark ? 0.12 : 0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: tier.accent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(tier.icon, color: tier.accent, size: 20),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tier.accent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              tier.badge,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              tier.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        tier.tagline,
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final h in tier.highlights)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.check_rounded, size: 15, color: tier.accent),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(h, style: const TextStyle(fontSize: 12.5)),
                              ),
                            ],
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

  Widget _buildAcademicPeriodCard(ColorScheme cs) {
    final store = AppSharedDataStore.instance;
    final activeYear = store.appNamHocCode;
    final activeHk = store.hocKy;
    final activeCap = store.capHoc;
    final years = store.selectableSchoolYears;
    final cachedYears = store.cachedYears;

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.calendar_month_rounded, color: cs.primary),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Năm học & Học kỳ mặc định',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${store.effectiveSchoolYear} • HK$activeHk',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Áp dụng đồng bộ cho toàn bộ tiện ích (Hồ sơ giáo dục, Sổ điểm, Học bạ, LBG, BGH). Dữ liệu được tách riêng theo từng năm học để chống nhầm lẫn.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            const Text(
              'Năm học mặc định',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: years.map((yCode) {
                final yInt = int.tryParse(yCode) ?? 2026;
                final selected = yCode == activeYear;
                return ChoiceChip(
                  label: Text('$yInt - ${yInt + 1}'),
                  selected: selected,
                  onSelected: (_) async {
                    if (selected) return;
                    await store.setNamHoc(yCode);
                    if (!mounted) return;
                    setState(() {});
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Đã chuyển sang năm học $yInt - ${yInt + 1} (dữ liệu đã tách riêng).',
                        ),
                      ),
                    );
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Học kỳ mặc định',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        children: [1, 2].map((hk) {
                          final selected = activeHk == hk;
                          return ChoiceChip(
                            label: Text('Học kỳ $hk'),
                            selected: selected,
                            onSelected: (_) async {
                              await store.setHocKy(hk);
                              if (mounted) setState(() {});
                            },
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Text(
              'Cấp học mặc định',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: const [
                (1, 'Tiểu học'),
                (2, 'THCS'),
                (3, 'THPT'),
              ].map((item) {
                final selected = activeCap == item.$1;
                return ChoiceChip(
                  label: Text(item.$2),
                  selected: selected,
                  onSelected: (_) async {
                    await store.setCapHoc(item.$1);
                    if (mounted) setState(() {});
                  },
                );
              }).toList(),
            ),
            if (cachedYears.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Kho lưu trữ theo năm học (${cachedYears.length} năm đã tạo)',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: cachedYears.map<Widget>((yCode) {
                  final yInt = int.tryParse(yCode) ?? 2026;
                  final isCurrent = yCode == activeYear;
                  return InputChip(
                    label: Text(
                      isCurrent ? '$yInt-${yInt + 1} (Đang dùng)' : '$yInt-${yInt + 1}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: isCurrent,
                    onPressed: isCurrent
                        ? null
                        : () async {
                            await store.setNamHoc(yCode);
                            if (mounted) setState(() {});
                          },
                    onDeleted: isCurrent
                        ? null
                        : () async {
                            await store.clearYearBucket(yCode);
                            if (!mounted) return;
                            setState(() {});
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Đã xóa bộ nhớ đệm năm học $yInt - ${yInt + 1}.'),
                              ),
                            );
                          },
                    deleteButtonTooltipMessage: 'Xóa cache năm học này',
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildVipRolesAndMatrixCard(ColorScheme cs) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final store = AppSharedDataStore.instance;

    return AnimatedBuilder(
      animation: Listenable.merge([store, appVipThemeNotifier]),
      builder: (context, _) {
        final activeTier = appVipThemeNotifier.value;
        final activeBadge = VipFeatureGate.badgeForUtilityTier(activeTier);
        final activeLabel = (activeBadge == 'ADMIN' || activeBadge == 'FREE')
            ? activeBadge
            : 'VIP $activeBadge';

        // Lấy trực tiếp vai trò & gói đề xuất từ Kho dữ liệu chung (fallback về kết quả cục bộ nếu có)
        final res = _detectedRolesResult;
        final List<String> roles = store.shortRoles.isNotEmpty
            ? store.shortRoles
            : ((res?['shortRoles'] is List && (res!['shortRoles'] as List).isNotEmpty)
                ? (res['shortRoles'] as List).map((e) => e.toString()).toList()
                : ((res?['roles'] is List)
                    ? (res!['roles'] as List).map((e) => e.toString()).toList()
                    : const <String>[]));
        final recTier = store.recommendedTier.isNotEmpty
            ? store.recommendedTier
            : (res?['recommendedTier'] ?? '').toString().toUpperCase();
        final err = (roles.isEmpty && res?['ok'] == false)
            ? (res?['error'] ?? '').toString()
            : '';

        return Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isDark
                  ? [
                      cs.primary.withValues(alpha: 0.28),
                      cs.secondary.withValues(alpha: 0.14),
                      const Color(0xFF0F172A),
                    ]
                  : [
                      cs.primary.withValues(alpha: 0.16),
                      cs.secondary.withValues(alpha: 0.08),
                      Colors.white,
                    ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: cs.primary.withValues(alpha: isDark ? 0.65 : 0.45),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: cs.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                blurRadius: 16,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [cs.primary, cs.secondary],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: cs.primary.withValues(alpha: 0.35),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Gói VIP & Vai trò vnEdu',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15.5),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        activeLabel,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (roles.isNotEmpty) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: roles
                        .map(
                          (r) => Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(alpha: isDark ? 0.22 : 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: cs.primary.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              r,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: isDark ? Colors.white : cs.primary,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  if (recTier.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded, size: 15, color: cs.primary),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'Gói đề xuất theo chức vụ: $recTier',
                              style: TextStyle(
                                fontSize: 12.4,
                                fontWeight: FontWeight.w800,
                                color: cs.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ] else
                  Text(
                    'Chức vụ & gói đề xuất sẽ tự động hiển thị từ Kho dữ liệu chung ngay khi bạn đăng nhập vnEdu.',
                    style: TextStyle(fontSize: 12.2, color: cs.onSurfaceVariant),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _showVipMatrixSheet,
                        icon: const Icon(Icons.view_list_rounded, size: 18),
                        label: const Text(
                          'So sánh quyền lợi 4 gói VIP',
                          style: TextStyle(fontSize: 12.8, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: 'Đồng bộ lại chức vụ từ vnEdu',
                      onPressed: _detectingRoles ? null : _runDetectVnEduRoles,
                      icon: _detectingRoles
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh_rounded, size: 19),
                    ),
                  ],
                ),
                if (err.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(err, style: TextStyle(fontSize: 12, color: cs.error)),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildAdminApiScannerCard(ColorScheme cs) {
    return ValueListenableBuilder<String>(
      valueListenable: appVipThemeNotifier,
      builder: (context, vipTier, _) {
        if (vipTier != 'admin') return const SizedBox.shrink();
        final summary = (_adminScanResult?['summary'] is Map)
            ? Map<String, dynamic>.from(_adminScanResult!['summary'] as Map)
            : const <String, dynamic>{};
        final filePath = (_adminScanResult?['filePath'] ?? '').toString();
        final fileName = (_adminScanResult?['fileName'] ?? '').toString();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 12),
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.deepOrange.withOpacity(0.45)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.deepOrange.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.radar_rounded,
                            color: Colors.deepOrange,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Flexible(
                                    child: Text(
                                      'Quét API & Phân quyền vnEdu',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.deepOrange,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: const Text(
                                      'ADMIN',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Tự động quét đệ quy đa tầng tới khi hết nhánh mới & lưu cộng dồn • 100% chỉ-đọc, ẩn token',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: (_runningAdminScan ||
                              widget.onRunAdminApiScan == null)
                          ? null
                          : () async {
                              setState(() {
                                _runningAdminScan = true;
                                _adminScanError = null;
                              });
                              try {
                                final res =
                                    await widget.onRunAdminApiScan!.call();
                                if (!mounted) return;
                                if (res['ok'] == true) {
                                  setState(() {
                                    _adminScanResult = res;
                                    _adminScanError = null;
                                  });
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        'Đã quét xong! Sẵn sàng xuất file ${res['fileName'] ?? ''}',
                                      ),
                                    ),
                                  );
                                } else {
                                  setState(() {
                                    _adminScanError = (res['error'] ??
                                            'Không thể quét API vnEdu.')
                                        .toString();
                                  });
                                }
                              } catch (e) {
                                if (!mounted) return;
                                setState(() {
                                  _adminScanError = 'Lỗi quét: $e';
                                });
                              } finally {
                                if (mounted) {
                                  setState(() => _runningAdminScan = false);
                                }
                              }
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.deepOrange,
                        foregroundColor: Colors.white,
                      ),
                      icon: _runningAdminScan
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.search_rounded, size: 18),
                      label: Text(
                        _runningAdminScan
                            ? 'Đang quét đệ quy đa tầng tới tận cùng...'
                            : 'Quét sâu tới tận cùng & Cộng dồn (Chỉ đọc)',
                      ),
                    ),
                    if (_adminScanError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: cs.errorContainer.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _adminScanError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                    if (_adminScanResult != null &&
                        _adminScanResult!['ok'] == true) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _buildAdminStatChip(
                            cs,
                            'Modules',
                            '${summary['modulesCount'] ?? 0}',
                            Colors.indigo,
                          ),
                          _buildAdminStatChip(
                            cs,
                            'Tổng API',
                            '${summary['totalEndpoints'] ?? 0}',
                            Colors.deepOrange,
                          ),
                          _buildAdminStatChip(
                            cs,
                            'API Đọc',
                            '${summary['readEndpoints'] ?? 0}',
                            Colors.teal,
                          ),
                          _buildAdminStatChip(
                            cs,
                            'API Ghi',
                            '${summary['writeEndpoints'] ?? 0}',
                            Colors.amber.shade800,
                          ),
                          _buildAdminStatChip(
                            cs,
                            'Mục Menu',
                            '${summary['menuItemsCount'] ?? 0}',
                            Colors.blue,
                          ),
                          _buildAdminStatChip(
                            cs,
                            'Khóa Quyền',
                            '${summary['permissionKeysCount'] ?? 0}',
                            Colors.purple,
                          ),
                          _buildAdminStatChip(
                            cs,
                            'File JS quét',
                            '${summary['scannedJsFiles'] ?? 0}',
                            Colors.blueGrey,
                          ),
                          _buildAdminStatChip(
                            cs,
                            summary['exhausted'] == true
                                ? 'Đã vét cạn'
                                : 'Tầng quét',
                            '${summary['wavesCompleted'] ?? 1} tầng',
                            Colors.deepPurple,
                          ),
                          if (summary.containsKey('appCallOkCount') ||
                              summary.containsKey('appStaticJsOkCount'))
                            _buildAdminStatChip(
                              cs,
                              'App OK',
                              '${((summary['appCallOkCount'] as num?)?.toInt() ?? 0) + ((summary['appStaticJsOkCount'] as num?)?.toInt() ?? 0)}',
                              Colors.green.shade700,
                            ),
                          if (summary.containsKey('csrfErrorCount'))
                            _buildAdminStatChip(
                              cs,
                              'Lỗi CSRF',
                              '${summary['csrfErrorCount'] ?? 0}',
                              (summary['csrfErrorCount'] ?? 0) == 0
                                  ? Colors.teal
                                  : Colors.red.shade700,
                            ),
                          if (summary.containsKey('liveXhrCapturedCount'))
                            _buildAdminStatChip(
                              cs,
                              'Live XHR',
                              '${summary['liveXhrCapturedCount'] ?? 0}',
                              Colors.cyan.shade700,
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Tích lũy lần #${_adminScanResult?['runCount'] ?? 1}'
                        '${(summary['newlyAddedEndpoints'] ?? 0) > 0 ? ' • +${summary['newlyAddedEndpoints']} API mới' : ''}'
                        ' • $fileName',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: (filePath.isEmpty ||
                                      widget.onShareAdminScanFile == null)
                                  ? null
                                  : () => widget.onShareAdminScanFile!
                                      .call(filePath, fileName),
                              icon: const Icon(Icons.share_rounded, size: 18),
                              label: const Text('Xuất & Chia sẻ JSON'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Xóa bộ nhớ quét cộng dồn',
                            onPressed: _runningAdminScan
                                ? null
                                : () async {
                                    await AdminVnEduScannerService
                                        .clearSavedCatalog();
                                    if (!mounted) return;
                                    setState(() {
                                      _adminScanResult = null;
                                      _adminScanError = null;
                                    });
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Đã xóa bộ nhớ quét API cộng dồn.',
                                        ),
                                      ),
                                    );
                                  },
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: cs.error,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
