import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/offline_cache_service.dart';
import '../services/auto_activity_log_service.dart';
import '../services/lesson_alarm_service.dart';
import '../services/law_update_service.dart';
import '../services/hidden_reminders_service.dart';

class NotificationsScreen extends StatefulWidget {
  final OfflineDashboardData data;
  final LessonBellSettings bellSettings;
  final bool hasAccount;
  final bool isSyncing;
  final Future<void> Function() onSyncOfflineData;
  final void Function(int tuan, int thuNum) onJumpToTimetable;
  final VoidCallback onJumpToKhdhIssues;
  final VoidCallback onJumpToLbgExport;
  final VoidCallback onJumpToAccounts;
  final VoidCallback onJumpToKySoSdb;
  final void Function({int subTab, String? mineFilter, bool autoSelectAll}) onJumpToGiaoAn;
  final Future<void> Function() onAutoFillSoKetGvcn;
  final bool isFillingSoKet;
  final ValueChanged<bool>? onToggleLockScreenTodo;
  final ValueChanged<String>? onChangeLiveLessonDisplayMode;
  final PendingLawUpdate? pendingLawUpdate;
  final AppliedLawConfig appliedLawConfig;
  final int lastLawCheckMs;
  final bool isCheckingLaw;
  final Future<void> Function()? onCheckLawNow;
  final Future<void> Function()? onApplyLawUpdate;
  final Future<void> Function()? onDismissLawUpdate;

  const NotificationsScreen({
    super.key,
    required this.data,
    required this.bellSettings,
    required this.hasAccount,
    required this.isSyncing,
    required this.onSyncOfflineData,
    required this.onJumpToTimetable,
    required this.onJumpToKhdhIssues,
    required this.onJumpToLbgExport,
    required this.onJumpToAccounts,
    required this.onJumpToKySoSdb,
    required this.onJumpToGiaoAn,
    required this.onAutoFillSoKetGvcn,
    this.isFillingSoKet = false,
    this.onToggleLockScreenTodo,
    this.onChangeLiveLessonDisplayMode,
    this.pendingLawUpdate,
    this.appliedLawConfig = const AppliedLawConfig(),
    this.lastLawCheckMs = 0,
    this.isCheckingLaw = false,
    this.onCheckLawNow,
    this.onApplyLawUpdate,
    this.onDismissLawUpdate,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  /// 0 = Nhắc nhở, 1 = Đã ẩn
  int _subTab = 0;

  Future<void> _showHideActionSheet(
    BuildContext context, {
    required String reminderKey,
    required String title,
    required bool isHidden,
  }) async {
    HapticFeedback.mediumImpact();
    final cs = Theme.of(context).colorScheme;
    final action = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isHidden
                    ? 'Bỏ ẩn sẽ đưa nhắc nhở này quay lại tab Nhắc nhở và bật lại thông báo điện thoại khi chưa hoàn thành.'
                    : 'Nhắc nhở sẽ chuyển sang tab Đã ẩn (khi chưa hoàn thành) và không nhảy thông báo điện thoại nữa.',
                style: TextStyle(
                  fontSize: 13,
                  color: cs.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.of(sheetCtx).pop(true),
                  icon: Icon(
                    isHidden
                        ? Icons.notifications_active_rounded
                        : Icons.notifications_off_rounded,
                    size: 19,
                  ),
                  label: Text(
                    isHidden ? 'Bỏ ẩn nhắc nhở này' : 'Ẩn nhắc nhở này',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetCtx).pop(false),
                  child: const Text('Đóng'),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (action != true || !mounted) return;
    if (isHidden) {
      await HiddenRemindersService.instance.unhide(reminderKey);
    } else {
      await HiddenRemindersService.instance.hide(reminderKey);
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(this.context);
    messenger?.hideCurrentSnackBar();
    final ctrl = messenger?.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        dismissDirection: DismissDirection.horizontal,
        duration: const Duration(milliseconds: 2200),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(
          isHidden
              ? 'Đã bỏ ẩn và bật lại thông báo điện thoại.'
              : 'Đã ẩn nhắc nhở & tắt thông báo điện thoại.',
        ),
        action: SnackBarAction(
          label: 'Hoàn tác',
          onPressed: () {
            if (isHidden) {
              HiddenRemindersService.instance.hide(reminderKey);
            } else {
              HiddenRemindersService.instance.unhide(reminderKey);
            }
          },
        ),
      ),
    );
    Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        try {
          ctrl?.close();
        } catch (_) {
          messenger?.hideCurrentSnackBar();
        }
      }
    });
  }

  Widget _wrapLongPress({
    required BuildContext context,
    required String reminderKey,
    required String title,
    required bool isHidden,
    required Widget child,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _showHideActionSheet(
        context,
        reminderKey: reminderKey,
        title: title,
        isHidden: isHidden,
      ),
      child: child,
    );
  }

  Widget _buildSubTabPill({
    required BuildContext context,
    required String label,
    required int count,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = selected
        ? cs.primary
        : (isDark ? cs.surfaceContainerHigh : cs.surfaceContainerHighest.withValues(alpha: 0.65));
    final fg = selected ? cs.onPrimary : cs.onSurfaceVariant;
    final badgeBg = selected
        ? cs.onPrimary.withValues(alpha: 0.2)
        : cs.primary.withValues(alpha: isDark ? 0.22 : 0.13);
    final badgeFg = selected ? cs.onPrimary : cs.primary;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: badgeFg,
                    ),
                  ),
                ),
              ],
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
    final data = widget.data;
    final bellSettings = widget.bellSettings;

    final finishedUnsignedAlerts =
        LessonAlarmService.filterFinishedUnsignedAlerts(
      data.unsignedAlerts,
      bellSettings,
    );
    final needCreateNextWeekLbg =
        LessonAlarmService.shouldShowNextWeekLbgReminder(
      data.lessons,
      bellSettings,
    );
    final kySoTotalPending = data.kySoGvbmPendingCount +
        data.kySoGvcnReadyCount +
        data.kySoBghPendingCount;
    final showKySoAlert =
        bellSettings.kySoSdbReminderEnabled && kySoTotalPending > 0;
    final showSoKetAlert = bellSettings.soKetGvcnReminderEnabled &&
        data.soKetMissingWeekLabels.isNotEmpty;
    final rawFilteredPpct = LessonAlarmService.countFilteredPpctIssues(
      data.lessons,
      data.ppctIssueCount,
      bellSettings,
    );
    // Không ẩn lỗi PPCT trong Thông báo ngay cả khi người dùng lọc môn chính
    final filteredPpctIssueCount =
        rawFilteredPpct > 0 ? rawFilteredPpct : data.ppctIssueCount;
    final showGiaoAnUnsigned = data.giaoAnUnsignedGvCount > 0;
    final showGiaoAnPendingReview = data.giaoAnPendingReviewCount > 0;
    final showGiaoAnRejected = data.giaoAnRejectedCount > 0;
    final showGiaoAnMissing =
        data.giaoAnMissingSubjects.isNotEmpty && data.giaoAnMissingWeekNum > 0;
    final showLbgTransfer = data.lbgMissingTransferWeeks.isNotEmpty;
    final showPpctAlert = filteredPpctIssueCount > 0;
    final showLawUpdate = widget.pendingLawUpdate != null;
    final showNoAccount = !widget.hasAccount;

    return ValueListenableBuilder<Set<String>>(
      valueListenable: HiddenRemindersService.instance.hiddenKeysNotifier,
      builder: (context, hiddenKeys, _) {
        bool matchesTab(String key) {
          final isHidden = hiddenKeys.contains(key);
          return _subTab == 1 ? isHidden : !isHidden;
        }

        int countForTab(bool hiddenTab) {
          bool pick(String key) =>
              hiddenTab ? hiddenKeys.contains(key) : !hiddenKeys.contains(key);
          int c = 0;
          if (showLawUpdate && pick(HiddenRemindersService.kLawUpdate)) c++;
          if (showNoAccount && pick(HiddenRemindersService.kNoAccount)) c++;
          if (showKySoAlert && pick(HiddenRemindersService.kKySoSdb)) c++;
          if (showGiaoAnUnsigned && pick(HiddenRemindersService.kGiaoAnUnsigned)) c++;
          if (showGiaoAnPendingReview &&
              pick(HiddenRemindersService.kGiaoAnPendingReview)) c++;
          if (showGiaoAnRejected && pick(HiddenRemindersService.kGiaoAnRejected)) c++;
          if (showGiaoAnMissing && pick(HiddenRemindersService.kGiaoAnMissing)) c++;
          if (showSoKetAlert && pick(HiddenRemindersService.kSoKetGvcn)) c++;
          if (needCreateNextWeekLbg &&
              pick(HiddenRemindersService.kNextWeekLbg)) c++;
          if (showLbgTransfer && pick(HiddenRemindersService.kLbgTransfer)) c++;
          if (showPpctAlert && pick(HiddenRemindersService.kPpctIssues)) c++;
          for (final a in finishedUnsignedAlerts) {
            final k = HiddenRemindersService.unsignedSdbKey(
              a.tuan,
              a.ngay,
              a.tiet,
              a.lop,
            );
            if (pick(k)) c++;
          }
          return c;
        }

        final activeTaskCount = countForTab(false);
        final hiddenTaskCount = countForTab(true);
        final currentTabCount = _subTab == 0 ? activeTaskCount : hiddenTaskCount;
        final isHiddenTab = _subTab == 1;

        final visibleUnsignedAlerts = finishedUnsignedAlerts.where((a) {
          final k = HiddenRemindersService.unsignedSdbKey(
            a.tuan,
            a.ngay,
            a.tiet,
            a.lop,
          );
          return matchesTab(k);
        }).toList();

        return RefreshIndicator(
          onRefresh: widget.onSyncOfflineData,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
            children: [
              Row(
                children: [
                  _buildSubTabPill(
                    context: context,
                    label: 'Nhắc nhở',
                    count: activeTaskCount,
                    icon: Icons.notifications_active_outlined,
                    selected: _subTab == 0,
                    onTap: () => setState(() => _subTab = 0),
                  ),
                  const SizedBox(width: 8),
                  _buildSubTabPill(
                    context: context,
                    label: 'Đã ẩn',
                    count: hiddenTaskCount,
                    icon: Icons.notifications_off_outlined,
                    selected: _subTab == 1,
                    onTap: () => setState(() => _subTab = 1),
                  ),
                ],
              ),
              if (currentTabCount > 0) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(
                      Icons.touch_app_outlined,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        isHiddenTab
                            ? 'Các mục đã ẩn tự biến mất khi hoàn thành. Ấn giữ để bỏ ẩn.'
                            : 'Ấn giữ vào một thông báo để ẩn nhắc nhở & tắt thông báo điện thoại.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              if (showLawUpdate && matchesTab(HiddenRemindersService.kLawUpdate)) ...[
                _wrapLongPress(
                  context: context,
                  reminderKey: HiddenRemindersService.kLawUpdate,
                  title: 'Phát hiện cập nhật luật mới cho giáo viên',
                  isHidden: isHiddenTab,
                  child: Card(
                    elevation: 0,
                    color: isDark
                        ? const Color(0xFF0F2942)
                        : const Color(0xFFEFF6FF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.45),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.gavel_rounded,
                                color: Color(0xFF2563EB),
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Phát hiện cập nhật luật mới cho giáo viên',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                    color: Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          for (final line in widget.pendingLawUpdate!.changeSummaries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '• $line',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                          for (final h in widget.pendingLawUpdate!.newsHeadlines)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                '📰 $h',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (widget.pendingLawUpdate!.sourceLabel.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Nguồn: ${widget.pendingLawUpdate!.sourceLabel}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: widget.onApplyLawUpdate,
                                  icon: const Icon(
                                    Icons.system_update_alt_rounded,
                                    size: 17,
                                  ),
                                  label: const Text('Cập nhật dữ liệu theo luật mới'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: widget.onDismissLawUpdate,
                                child: const Text('Bỏ qua'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              if (currentTabCount == 0)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          isHiddenTab
                              ? Icons.visibility_off_outlined
                              : Icons.notifications_none_rounded,
                          size: 42,
                          color: isHiddenTab
                              ? cs.onSurfaceVariant
                              : (isDark
                                  ? const Color(0xFF2DD4BF)
                                  : Colors.teal.shade700),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isHiddenTab
                              ? 'Chưa có nhắc nhở nào đang ẩn.'
                              : (data.lastSyncedAt.isEmpty
                                  ? 'Chưa có dữ liệu nhắc nhở. Hãy kéo xuống để đồng bộ với vnEdu.'
                                  : 'Tuyệt vời! Hiện không có việc nào cần làm.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: cs.onSurface,
                            fontWeight: FontWeight.w600,
                            fontSize: 14.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          isHiddenTab
                              ? 'Ấn giữ vào một thông báo ở tab Nhắc nhở để ẩn tạm thời và tắt thông báo điện thoại.'
                              : (hiddenTaskCount > 0
                                  ? 'Bạn đang ẩn $hiddenTaskCount nhắc nhở chưa hoàn thành ở tab Đã ẩn.'
                                  : (data.lastSyncedAt.isNotEmpty
                                      ? 'Sổ đầu bài, Ký số SmartCA, Sơ kết GVCN và Lịch báo giảng đều đã hoàn tất. Kéo xuống để kiểm tra lại.'
                                      : '')),
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: cs.onSurfaceVariant,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else ...[
                if (showNoAccount && matchesTab(HiddenRemindersService.kNoAccount))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kNoAccount,
                    title: 'Chưa lưu tài khoản đăng nhập',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF172554)
                          : const Color(0xFFE0F2FE),
                      child: ListTile(
                        leading: Icon(
                          Icons.key_rounded,
                          color: isDark
                              ? const Color(0xFF60A5FA)
                              : const Color(0xFF1D4ED8),
                        ),
                        title: const Text(
                          'Chưa lưu tài khoản đăng nhập',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: const Text(
                          'Lưu tài khoản trong tab Cài đặt để tự động đăng nhập SSO vnEdu.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: widget.onJumpToAccounts,
                          child: const Text('Cài đặt'),
                        ),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kNoAccount,
                          title: 'Chưa lưu tài khoản đăng nhập',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showKySoAlert && matchesTab(HiddenRemindersService.kKySoSdb))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kKySoSdb,
                    title: 'Có $kySoTotalPending tệp SĐB điện tử cần ký số',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF1E1B4B)
                          : const Color(0xFFEEF2FF),
                      child: ListTile(
                        leading: Icon(
                          Icons.draw_rounded,
                          color: isDark
                              ? const Color(0xFFA5B4FC)
                              : const Color(0xFF4338CA),
                        ),
                        title: Text(
                          'Có $kySoTotalPending tệp SĐB điện tử cần ký số',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFE0E7FF)
                                : const Color(0xFF312E81),
                          ),
                        ),
                        subtitle: Text(
                          [
                            if (data.kySoGvbmPendingCount > 0)
                              '${data.kySoGvbmPendingCount} tệp GVBM',
                            if (data.kySoGvcnReadyCount > 0)
                              '${data.kySoGvcnReadyCount} tệp GVCN đã đủ môn phụ',
                            if (data.kySoBghPendingCount > 0)
                              '${data.kySoBghPendingCount} tệp BGH',
                            if (data.kySoPendingNames.isNotEmpty)
                              data.kySoPendingNames.take(3).join(', ') +
                                  (data.kySoPendingNames.length > 3 ? '...' : ''),
                          ].join(' • '),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: widget.onJumpToKySoSdb,
                          child: const Text('Ký số ngay'),
                        ),
                        onTap: widget.onJumpToKySoSdb,
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kKySoSdb,
                          title: 'Có $kySoTotalPending tệp SĐB điện tử cần ký số',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showGiaoAnUnsigned &&
                    matchesTab(HiddenRemindersService.kGiaoAnUnsigned))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kGiaoAnUnsigned,
                    title:
                        'Có ${data.giaoAnUnsignedGvCount} giáo án của tôi chưa ký số',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF2E1065)
                          : const Color(0xFFF5F3FF),
                      child: ListTile(
                        leading: Icon(
                          Icons.draw_rounded,
                          color: isDark
                              ? const Color(0xFFC4B5FD)
                              : const Color(0xFF6D28D9),
                        ),
                        title: Text(
                          'Có ${data.giaoAnUnsignedGvCount} giáo án của tôi chưa ký số',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFEDE9FE)
                                : const Color(0xFF4C1D95),
                          ),
                        ),
                        subtitle: Text(
                          data.giaoAnUnsignedNames.isNotEmpty
                              ? data.giaoAnUnsignedNames.take(3).join(', ') +
                                  (data.giaoAnUnsignedNames.length > 3 ? '...' : '')
                              : 'Chạm để mở Quản lý Giáo án và ký số SmartCA.',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: () => widget.onJumpToGiaoAn(
                            subTab: 0,
                            mineFilter: 'unsigned',
                            autoSelectAll: true,
                          ),
                          child: const Text('Ký số ngay'),
                        ),
                        onTap: () => widget.onJumpToGiaoAn(
                          subTab: 0,
                          mineFilter: 'unsigned',
                          autoSelectAll: true,
                        ),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kGiaoAnUnsigned,
                          title:
                              'Có ${data.giaoAnUnsignedGvCount} giáo án của tôi chưa ký số',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showGiaoAnPendingReview &&
                    matchesTab(HiddenRemindersService.kGiaoAnPendingReview))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kGiaoAnPendingReview,
                    title:
                        'Có ${data.giaoAnPendingReviewCount} giáo án Tổ BM chờ duyệt',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF172554)
                          : const Color(0xFFEFF6FF),
                      child: ListTile(
                        leading: Icon(
                          Icons.rate_review_rounded,
                          color: isDark
                              ? const Color(0xFF93C5FD)
                              : const Color(0xFF1D4ED8),
                        ),
                        title: Text(
                          'Có ${data.giaoAnPendingReviewCount} giáo án Tổ BM chờ duyệt',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFDBEAFE)
                                : const Color(0xFF1E3A8A),
                          ),
                        ),
                        subtitle: Text(
                          data.giaoAnPendingReviewNames.isNotEmpty
                              ? data.giaoAnPendingReviewNames.take(3).join(', ') +
                                  (data.giaoAnPendingReviewNames.length > 3
                                      ? '...'
                                      : '')
                              : 'Chạm để mở Quản lý Giáo án và duyệt bài.',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: () => widget.onJumpToGiaoAn(subTab: 1),
                          child: const Text('Duyệt ngay'),
                        ),
                        onTap: () => widget.onJumpToGiaoAn(subTab: 1),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kGiaoAnPendingReview,
                          title:
                              'Có ${data.giaoAnPendingReviewCount} giáo án Tổ BM chờ duyệt',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showGiaoAnRejected &&
                    matchesTab(HiddenRemindersService.kGiaoAnRejected))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kGiaoAnRejected,
                    title:
                        'Có ${data.giaoAnRejectedCount} giáo án bị từ chối cần sửa',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF450A0A)
                          : const Color(0xFFFEF2F2),
                      child: ListTile(
                        leading: Icon(
                          Icons.assignment_late_rounded,
                          color: isDark
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFFB91C1C),
                        ),
                        title: Text(
                          'Có ${data.giaoAnRejectedCount} giáo án bị từ chối cần sửa',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFFEE2E2)
                                : const Color(0xFF7F1D1D),
                          ),
                        ),
                        subtitle: const Text(
                          'Chạm để mở Quản lý Giáo án, xem lý do và nộp lại.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: () => widget.onJumpToGiaoAn(
                            subTab: 0,
                            mineFilter: 'rejected',
                          ),
                          child: const Text('Xem ngay'),
                        ),
                        onTap: () => widget.onJumpToGiaoAn(
                          subTab: 0,
                          mineFilter: 'rejected',
                        ),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kGiaoAnRejected,
                          title:
                              'Có ${data.giaoAnRejectedCount} giáo án bị từ chối cần sửa',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showGiaoAnMissing &&
                    matchesTab(HiddenRemindersService.kGiaoAnMissing))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kGiaoAnMissing,
                    title:
                        'Tuần ${data.giaoAnMissingWeekNum} còn thiếu ${data.giaoAnMissingSubjects.length} giáo án (theo LBG)',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF422006)
                          : const Color(0xFFFFFBEB),
                      child: ListTile(
                        leading: Icon(
                          Icons.warning_amber_rounded,
                          color: isDark
                              ? const Color(0xFFFCD34D)
                              : const Color(0xFFD97706),
                        ),
                        title: Text(
                          'Tuần ${data.giaoAnMissingWeekNum} còn thiếu ${data.giaoAnMissingSubjects.length} giáo án (theo LBG)',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFFEF3C7)
                                : const Color(0xFF78350F),
                          ),
                        ),
                        subtitle: Text(
                          data.giaoAnMissingSubjects.join(', '),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: () => widget.onJumpToGiaoAn(subTab: 0),
                          child: const Text('Mở ngay'),
                        ),
                        onTap: () => widget.onJumpToGiaoAn(subTab: 0),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kGiaoAnMissing,
                          title:
                              'Tuần ${data.giaoAnMissingWeekNum} còn thiếu ${data.giaoAnMissingSubjects.length} giáo án (theo LBG)',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showSoKetAlert && matchesTab(HiddenRemindersService.kSoKetGvcn))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kSoKetGvcn,
                    title:
                        'Chưa điền Sơ kết GVCN Tháng ${data.soKetMonth} (${data.soKetMissingWeekLabels.length} tuần)',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF042F2E)
                          : const Color(0xFFF0FDFA),
                      child: ListTile(
                        leading: Icon(
                          Icons.fact_check_rounded,
                          color: isDark
                              ? const Color(0xFF2DD4BF)
                              : const Color(0xFF0F766E),
                        ),
                        title: Text(
                          'Chưa điền Sơ kết GVCN Tháng ${data.soKetMonth} (${data.soKetMissingWeekLabels.length} tuần)',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFCCFBF1)
                                : const Color(0xFF115E59),
                          ),
                        ),
                        subtitle: Text(
                          '${data.soKetLopName.isNotEmpty ? 'Lớp ${data.soKetLopName} • ' : ''}${data.soKetMissingWeekLabels.join(', ')}${data.soKetTotalWeeksInMonth > 0 ? ' (Tháng có ${data.soKetTotalWeeksInMonth} tuần theo LBG)' : ''}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: FilledButton.tonal(
                          onPressed: widget.isFillingSoKet
                              ? null
                              : widget.onAutoFillSoKetGvcn,
                          child: Text(
                            widget.isFillingSoKet ? 'Đang điền...' : 'Điền ngay',
                          ),
                        ),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kSoKetGvcn,
                          title:
                              'Chưa điền Sơ kết GVCN Tháng ${data.soKetMonth} (${data.soKetMissingWeekLabels.length} tuần)',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (needCreateNextWeekLbg &&
                    matchesTab(HiddenRemindersService.kNextWeekLbg))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kNextWeekLbg,
                    title: 'Chưa tạo Lịch báo giảng tuần sau',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF422006)
                          : const Color(0xFFFFFBEB),
                      child: ListTile(
                        leading: Icon(
                          Icons.event_note_rounded,
                          color: isDark
                              ? const Color(0xFFFBBF24)
                              : const Color(0xFFD97706),
                        ),
                        title: Text(
                          'Chưa tạo Lịch báo giảng tuần sau',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFFDE68A)
                                : const Color(0xFF92400E),
                          ),
                        ),
                        subtitle: Text(
                          'Tuần tới (${LessonAlarmService.nextWeekRangeLabel()}) chưa có tiết nào trong LBG (nhắc từ ${LessonAlarmService.weekdayLabel(bellSettings.lbgNextWeekReminderWeekday)}). Chạm để mở Lịch báo giảng.',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: widget.onJumpToKhdhIssues,
                          child: const Text('Tạo LBG'),
                        ),
                        onTap: widget.onJumpToKhdhIssues,
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kNextWeekLbg,
                          title: 'Chưa tạo Lịch báo giảng tuần sau',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showLbgTransfer &&
                    matchesTab(HiddenRemindersService.kLbgTransfer))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kLbgTransfer,
                    title:
                        'Chưa kết chuyển LBG đã duyệt (Tuần ${data.lbgMissingTransferWeeks.join(', ')})',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      color: isDark
                          ? const Color(0xFFF59E0B).withValues(alpha: 0.14)
                          : const Color(0xFFFFFBEB),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: isDark
                              ? const Color(0xFFFBBF24).withValues(alpha: 0.45)
                              : const Color(0xFFFDE68A),
                        ),
                      ),
                      child: ListTile(
                        leading: Icon(
                          Icons.drive_file_move_rounded,
                          color: isDark
                              ? const Color(0xFFFCD34D)
                              : Colors.amber.shade800,
                        ),
                        title: Text(
                          'Chưa kết chuyển LBG đã duyệt (Tuần ${data.lbgMissingTransferWeeks.join(', ')})',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: isDark
                                ? const Color(0xFFFDE68A)
                                : Colors.amber.shade900,
                          ),
                        ),
                        subtitle: Text(
                          'BGH đã duyệt tới Tuần ${data.lbgMaxApprovedWeek}. Mở Xuất Lịch báo giảng để kết chuyển & ký số.',
                          style: const TextStyle(fontSize: 12),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: widget.onJumpToLbgExport,
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kLbgTransfer,
                          title:
                              'Chưa kết chuyển LBG đã duyệt (Tuần ${data.lbgMissingTransferWeeks.join(', ')})',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                if (showPpctAlert && matchesTab(HiddenRemindersService.kPpctIssues))
                  _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kPpctIssues,
                    title: 'Cảnh báo nhảy tiết PPCT ($filteredPpctIssueCount dòng)',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      color: isDark
                          ? const Color(0xFF450A0A)
                          : const Color(0xFFFEF2F2),
                      child: ListTile(
                        leading: Icon(
                          Icons.rule_folder_rounded,
                          color: isDark
                              ? const Color(0xFFFCA5A5)
                              : Colors.red.shade700,
                        ),
                        title: Text(
                          'Cảnh báo nhảy tiết PPCT ($filteredPpctIssueCount dòng)',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: isDark
                                ? const Color(0xFFFCA5A5)
                                : Colors.red.shade800,
                          ),
                        ),
                        subtitle: const Text(
                          'Chạm để mở Lịch báo giảng kiểm tra và phân tích KHDH.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                        trailing: TextButton(
                          onPressed: widget.onJumpToKhdhIssues,
                          child: const Text('Kiểm tra'),
                        ),
                        onTap: widget.onJumpToKhdhIssues,
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: HiddenRemindersService.kPpctIssues,
                          title:
                              'Cảnh báo nhảy tiết PPCT ($filteredPpctIssueCount dòng)',
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  ),

                ...visibleUnsignedAlerts.map((a) {
                  final remKey = HiddenRemindersService.unsignedSdbKey(
                    a.tuan,
                    a.ngay,
                    a.tiet,
                    a.lop,
                  );
                  final remTitle =
                      'Chưa ký SĐB • ${a.lop} • ${a.mon} • Tuần ${a.tuan} (${a.tiet})';
                  return _wrapLongPress(
                    context: context,
                    reminderKey: remKey,
                    title: remTitle,
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: Colors.orange.withValues(alpha: 0.14),
                          foregroundColor: isDark
                              ? const Color(0xFFFDBA74)
                              : Colors.orange.shade900,
                          child: Text(
                            a.lop,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        title: Text(
                          'Chưa ký SĐB • ${a.mon} • Tuần ${a.tuan}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                        subtitle: Text(
                          '${a.thuBuoi} • ${a.tiet} • Ngày ${a.ngay} (${a.soTiet} tiết)',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => widget.onJumpToTimetable(a.tuan, a.thuNum),
                        onLongPress: () => _showHideActionSheet(
                          context,
                          reminderKey: remKey,
                          title: remTitle,
                          isHidden: isHiddenTab,
                        ),
                      ),
                    ),
                  );
                }),
              ],
              FutureBuilder<List<AutoActivityLogEntry>>(
                future: AutoActivityLogService.loadLogs(),
                builder: (context, snap) {
                  if (!matchesTab(HiddenRemindersService.kSystemErrors)) {
                    return const SizedBox.shrink();
                  }
                  final all = snap.data ?? const <AutoActivityLogEntry>[];
                  final cutoff =
                      DateTime.now().subtract(const Duration(hours: 24));
                  final recentErrors = all
                      .where((e) =>
                          (e.category == 'error' || e.status == 'error') &&
                          e.timestamp.isAfter(cutoff))
                      .take(5)
                      .toList();
                  if (recentErrors.isEmpty) return const SizedBox.shrink();
                  return _wrapLongPress(
                    context: context,
                    reminderKey: HiddenRemindersService.kSystemErrors,
                    title:
                        'Cảnh báo lỗi hệ thống 24h qua (${recentErrors.length})',
                    isHidden: isHiddenTab,
                    child: Card(
                      margin: const EdgeInsets.only(top: 6, bottom: 10),
                      color: isDark
                          ? const Color(0xFF450A0A).withValues(alpha: 0.65)
                          : const Color(0xFFFEF2F2),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: Colors.red.withValues(alpha: isDark ? 0.5 : 0.35),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.bug_report_rounded,
                                  size: 19,
                                  color: isDark
                                      ? const Color(0xFFFCA5A5)
                                      : Colors.red.shade700,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Cảnh báo lỗi hệ thống 24h qua (${recentErrors.length})',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                      color: isDark
                                          ? const Color(0xFFFECACA)
                                          : Colors.red.shade900,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            for (final err in recentErrors)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• ${err.title}${err.count > 1 ? ' (×${err.count})' : ''}${err.detail.isNotEmpty ? ': ${err.detail.split('\n').first}' : ''}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurface,
                                  ),
                                ),
                              ),
                            Text(
                              'Mở Tiện ích → Nhật ký tự động → tab Báo lỗi để xem chi tiết hoặc sao chép gửi sửa lỗi.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
